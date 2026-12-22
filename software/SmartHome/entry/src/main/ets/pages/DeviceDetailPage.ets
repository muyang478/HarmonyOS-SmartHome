// ============================================================
// entry/pages/DeviceDetailPage.ets
// 设备详情页 — 基于 TSL 的全功能控制面板
//

//
// 核心渲染流程:
//   1. 接收路由参数 deviceId
//   2. 从 DeviceViewModel 获取 ThingModelDef + PropertyBag
//   3. 通过 DeviceDetailHelper.groupProperties() 按类型分组
//   4. 每组内由 ComponentFactory 根据 PropertyType 动态渲染组件
//   5. 属性变更 → 查找对应 Service → DeviceViewModel.sendAction()
//
// 分组渲染:
//   - 设备头部 (图标 + 名称 + 在线状态)
//   - 实时数据组 (rw='r')
//   - 开关控制组 (bool, rw='rw')
//   - 温度调节区域 (AC 专属)
//   - 模式设置组 (enum, rw='rw')
//   - 参数调节组 (range/int/float/string, rw='rw')
// ============================================================

import { router } from '@kit.ArkUI';
import {
  PropertyDef,
  PropertyType,
  EnumOption,
  PropertyBag,
  ThingModelDef,
  ThingModelRegistry,
  DeviceDetailHelper,
  PropertyGroups,
  GroupLabels,
  ServiceDef,
  EventHub,
  DeviceEvents,
  DeviceStatusChangedData,
  DeviceStateChangedData,
  Logger,
} from 'common';
import { DeviceViewModel, DeviceViewData } from '../viewmodel/DeviceViewModel';
import { ComponentFactory } from '../components/ComponentFactory';
import { EditDeviceDialog } from '../components/EditDeviceDialog';
import promptAction from '@ohos.promptAction';

const TAG = 'DeviceDetailPage';

@Entry
@Component
export struct DeviceDetailPage {
  @State deviceId: string = '';
  @State thingModel: ThingModelDef | undefined = undefined;
  @State groups: PropertyGroups = {
    boolGroup: [],
    enumGroup: [],
    rangeGroup: [],
    readonlyGroup: [],
  };
  @State isOnline: boolean = false;
  @State propBag: PropertyBag | undefined = undefined;
  @State refreshToken: number = 0;
  @State currentTemperature: number = 26;
  @State isPowerOn: boolean = false;
  @State displayName: string = '';
  @State room: string = '';
  @State intValueCache: Record<string, number> = {};
  /** EventHub 回调引用 (用于取消订阅) */
  private initStatusCallback: ((data: ESObject) => void) | null = null;
  private statusChangedCallback: ((data: ESObject) => void) | null = null;
  private updatedCallback: ((data: ESObject) => void) | null = null;
  private stateChangedCallback: ((data: ESObject) => void) | null = null;

  aboutToAppear(): void {
    const params = router.getParams() as Record<string, ESObject>;
    if (typeof params === 'object' && params !== null && typeof params['deviceId'] === 'string') {
      this.deviceId = params['deviceId'] as string;
    } else {
      Logger.warn(TAG, '路由参数缺少 deviceId');
      this.deviceId = '';
      return;
    }

    this.loadDeviceData();

    const hub = EventHub.getInstance();

    // 使用 once 捕获页面初始化期间可能到达的 STATUS_CHANGED 事件，
    // 避免 loadDeviceData 读取的 isOnline 与当前实际在线状态不一致。
    this.initStatusCallback = (data: ESObject) => {
      const payload = data as DeviceStatusChangedData;
      if (payload.deviceId === this.deviceId) {
        this.isOnline = payload.online;
        // 首次事件后切换为持续订阅
        if (this.initStatusCallback) {
          hub.off(DeviceEvents.STATUS_CHANGED, this.initStatusCallback);
          this.initStatusCallback = null;
        }
        hub.on(DeviceEvents.STATUS_CHANGED, this.statusChangedCallback!);
      }
    };
    hub.once(DeviceEvents.STATUS_CHANGED, this.initStatusCallback);

    // 持续订阅 STATUS_CHANGED（在 once 触发后激活）
    this.statusChangedCallback = (data: ESObject) => {
      const payload = data as DeviceStatusChangedData;
      if (payload.deviceId === this.deviceId) {
        this.isOnline = payload.online;
      }
    };

    this.updatedCallback = (_data: ESObject) => {
      this.refreshDisplayInfo();
    };
    hub.on(DeviceEvents.UPDATED, this.updatedCallback);

    // 监听 STATE_CHANGED，同步开关状态、intValueCache 并强制刷新只读属性。
    // 注意：这里必须无条件 refreshToken++。ArkUI V1 中 @State propBag 无法感知
    // @Track version 变化，只读属性（温度/湿度）的刷新依赖 refreshToken 强制重建。
    // 若只在 rw 属性变化时递增，会导致只读温度/湿度不再更新（回归）。
    this.stateChangedCallback = (data: ESObject) => {
      const payload = data as DeviceStateChangedData;
      if (payload.deviceId === this.deviceId && payload.state) {
        this.syncPowerState(payload.state);
        this.syncIntCache(payload.state);
        this.refreshToken++;
      }
    };
    hub.on(DeviceEvents.STATE_CHANGED, this.stateChangedCallback);
  }

  aboutToDisappear(): void {
    if (this.initStatusCallback) {
      EventHub.getInstance().off(DeviceEvents.STATUS_CHANGED, this.initStatusCallback);
      this.initStatusCallback = null;
    }
    if (this.statusChangedCallback) {
      EventHub.getInstance().off(DeviceEvents.STATUS_CHANGED, this.statusChangedCallback);
    }
    if (this.updatedCallback) {
      EventHub.getInstance().off(DeviceEvents.UPDATED, this.updatedCallback);
    }
    if (this.stateChangedCallback) {
      EventHub.getInstance().off(DeviceEvents.STATE_CHANGED, this.stateChangedCallback);
    }
  }

  build() {
    if (!this.deviceId || !this.thingModel || !this.propBag) {
      Column() {
        Text(this.deviceId ? '加载中...' : '设备 ID 无效')
          .fontSize(16)
          .fontColor('#999')
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.Center)
    } else {
      Scroll() {
        Column() {
          // 1. 设备头部 (图标 + 名称 + 在线状态)
          this.DeviceHeader()

          // 2. 实时数据组 (只读) — 传感器设备优先展示；灯设备不展示
          if (this.thingModel?.deviceType !== 'light') {
            this.RenderPropertyGroup(GroupLabels.READONLY, this.groups.readonlyGroup)
          }

          // 3. 开关控制组 (bool)
          this.RenderPropertyGroup(GroupLabels.BOOL, this.groups.boolGroup)

          // 4. 温度调节区域 (AC 专属，仅 rw 属性时显示)
          if (this.propBag && this.propBag.hasKey('temperature') && this.thingModel?.deviceType === 'air_conditioner') {
            this.RenderTemperature()
          }

          // 5. 其它设置组 (enum)
          this.RenderPropertyGroup(GroupLabels.ENUM, this.groups.enumGroup)

          // 6. 参数调节组 (range / int / float / string)
          this.RenderPropertyGroup(GroupLabels.RANGE, this.filterOutTemperatureDefs(this.groups.rangeGroup))
        }
        .width('100%')
        .padding({ bottom: 24 })
      }
      .width('100%')
      .height('100%')
      .id(`s${this.refreshToken}_o${this.isOnline ? 1 : 0}`)
    }
  }

  // ============================================================
  // 设备头部
  // ============================================================

  @Builder DeviceHeader() {
    Column() {
      Row({ space: 12 }) {
        // 类型图标
        if (this.thingModel) {
          Text(this.thingModel.icon)
            .fontSize(36)
        }

        Column() {
          // 设备名称
          Text(this.displayName || this.deviceId)
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })

          // 房间（未设置时为空）
          if (this.room && this.room !== '默认房间') {
            Text(this.room)
              .fontSize(13)
              .fontColor('#666')
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Blank()

        // 在线状态指示器
        Row({ space: 4 }) {
          Circle({ width: 8, height: 8 })
            .fill(this.isOnline ? '#44CC44' : '#CCCCCC')
          Text(this.isOnline ? '在线' : '离线')
            .fontSize(12)
            .fontColor(this.isOnline ? '#44CC44' : '#CCCCCC')
        }

        // 操作按钮
        Button() {
          Text('⋮')
            .fontSize(22)
            .fontWeight(FontWeight.Bold)
        }
        .backgroundColor(Color.Transparent)
        .width(36)
        .height(36)
        .margin({ left: 8 })
        .bindMenu([
          {
            value: '编辑设备',
            action: () => {
              this.showEditDeviceDialog();
            },
          },
          {
            value: '删除设备',
            action: () => {
              this.showDeleteConfirmDialog();
            },
          },
        ])
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 16, bottom: 8 })

      Divider()
        .strokeWidth(0.5)
        .color('#EEE')
        .margin({ bottom: 4 })
    }
  }

  // ============================================================
  // 属性分组渲染
  // ============================================================

  @Builder RenderPropertyGroup(title: string, defs: PropertyDef[]) {
    // ArkTS @Builder 中不能直接 return；条件渲染保证空数组不产生任何布局节点
    if (defs.length > 0) {
      Column() {
        // 分组标题
        Text(title)
          .fontSize(14)
          .fontColor('#999')
          .padding({ left: 16, top: 12, bottom: 4 })

        // 逐属性渲染 ComponentFactory
        // refreshToken 纳入 key 函数以确保属性变更后 ComponentFactory 实例
        // 被完全重建（而非回收），配合 ComponentFactory.build() 中的
        // propBag.version 依赖注册完成完整的响应式链路。
        ForEach(defs, (def: PropertyDef, _index: number) => {
          ComponentFactory({
            propDef: def,
            propBag: this.propBag!,
            isOnline: this.isOnline,
            isPowerOn: this.isPowerOn,
            intCurrentValue: this.getIntCacheValue(def),
            hasIntCache: this.hasIntCache(def),
            onChange: (propId: string, newValue: ESObject) => {
              this.onPropertyChanged(propId, newValue);
            },
          })
        }, (def: PropertyDef) => {
          // INT 组件的 key 不包含 refreshToken：温度/湿度（只读）更新时 refreshToken++
          // 会重建整个组件树，若 INT 输入框也含在 key 中，正在编辑的 TextInput 会
          // 失焦 → 键盘收缩。INT key 只依赖自身值，值不变则组件不被重建。
          // 只读/bool/enum 组件仍含 refreshToken，确保温度/湿度显示能强制刷新
          //（ArkUI V1 中 @State propBag 无法感知 @Track version 变化）。
          if (def.type === PropertyType.INT) {
            const intVal: string = `${this.getIntCacheValue(def)}`;
            return `${def.id}_o${this.isOnline ? 1 : 0}_p${this.isPowerOn ? 1 : 0}_i${intVal}`;
          }
          const rwToken: string = `_rw${this.refreshToken}`;
          return `${def.id}${rwToken}_o${this.isOnline ? 1 : 0}_p${this.isPowerOn ? 1 : 0}`;
        })
      }
      .width('100%')
    }
  }

  // ============================================================
  // 属性变更处理
  // ============================================================

  /**
   * 用户操作 UI 组件改变属性值时的回调
   *
   * 1. PropertyBag 已被 ComponentFactory 乐观更新 (UI 即时响应)
   * 2. 查找匹配的 Service → 构建参数 → 调用 DeviceViewModel.sendAction()
   * 3. 网关处理后会通过 WSS 推送确认状态
   */
  private onPropertyChanged(propId: string, newValue: ESObject): void {
    if (!this.isOnline) {
      promptAction.showToast({ message: '设备已离线，无法操作', duration: 2000 });
      return;
    }
    if (!this.thingModel) {
      return;
    }

    Logger.info(TAG, '属性变更');

    // ArkUI V1 中 @ObjectLink<PropertyBag> 的 @Track version 变更无法可靠触发
    // @ObjectLink 子组件重建，导致 Bool/Enum 按钮的 UI 状态无变化。
    // 通过递增 refreshToken 改变 ForEach key 来强制重建对应组件。
    const propDef: PropertyDef | undefined = this.thingModel
      ? this.thingModel.properties.find(p => p.id === propId)
      : undefined;
    if (propDef && (propDef.type === PropertyType.BOOL || propDef.type === PropertyType.ENUM)) {
      this.refreshToken++;
    }

    if (propId === 'power' || propId === 'powerState') {
      this.isPowerOn = Boolean(newValue);
    }

    // INT 属性：乐观更新 intValueCache，确保 UI 立即刷新
    if (this.thingModel) {
      const prop = this.thingModel.properties.find(p => p.id === propId);
      if (prop && prop.type === PropertyType.INT && typeof newValue === 'number') {
        const newCache: Record<string, number> = {};
        const cacheKeys: string[] = Object.keys(this.intValueCache);
        for (let i: number = 0; i < cacheKeys.length; i++) {
          newCache[cacheKeys[i]] = this.intValueCache[cacheKeys[i]];
        }
        newCache[propId] = newValue as number;
        this.intValueCache = newCache;
      }
    }

    const service: ServiceDef | undefined = DeviceDetailHelper.findServiceForProperty(
      propId,
      this.thingModel.services
    );

    if (!service) {
      Logger.warn(TAG, `属性 "${propId}" 无匹配服务`);
      return;
    }

    Logger.info(TAG, '属性变更');

    const params: Record<string, ESObject> = {};
    params[propId] = newValue;

    DeviceViewModel.getInstance().sendAction(this.deviceId, service.id, params)
      .then(() => {
        Logger.info(TAG, '控制指令已下发');
      });
  }

  // ============================================================
  // 数据加载
  // ============================================================

  /**
   * 从 DeviceViewModel 加载设备数据
   */
  private loadDeviceData(): void {
    const vm: DeviceViewModel = DeviceViewModel.getInstance();
    const deviceData = vm.getDeviceViewData(this.deviceId);
    if (!deviceData) {
      Logger.warn(TAG, '设备不存在于 ViewModel 中');
      return;
    }

    // 初始化分组结果
    const defs: PropertyDef[] = deviceData.propertyBag.getAllDefs();
    this.groups = DeviceDetailHelper.groupProperties(defs);

    const registry: ThingModelRegistry = ThingModelRegistry.getInstance();
    this.thingModel = registry.getModel(deviceData.info.deviceType);
    this.propBag = deviceData.propertyBag;
    this.isOnline = deviceData.info.online;
    this.displayName = deviceData.displayName || deviceData.info.deviceId;
    this.room = deviceData.room || '默认房间';
    // 同步当前温度到 @State，确保 RenderTemperature 实时刷新
    if (deviceData.propertyBag.hasKey('temperature')) {
      this.currentTemperature = deviceData.propertyBag.get<number>('temperature');
    }
    // 同步电源状态 (兼容 power / powerState)
    if (deviceData.propertyBag.hasKey('power')) {
      const pwrVal: ESObject = deviceData.propertyBag.get('power');
      this.isPowerOn = Boolean(pwrVal);
    } else if (deviceData.propertyBag.hasKey('powerState')) {
      const pwrVal: ESObject = deviceData.propertyBag.get('powerState');
      this.isPowerOn = Boolean(pwrVal);
    }
    // 同步所有 INT 属性到 intValueCache（解决 ArkUI V1 @Prop 不更新的问题）
    this.initIntCache();
    // 递增刷新令牌，确保重新进入页面时 @ObjectLink 子组件正确初始化
    this.refreshToken++;
  }

  private initIntCache(): void {
    if (!this.thingModel) {
      return;
    }
    const cache: Record<string, number> = {};
    for (const prop of this.thingModel.properties) {
      if (prop.type === PropertyType.INT && prop.rw === 'rw') {
        const val: number = this.propBag!.get<number>(prop.id);
        cache[prop.id] = val;
      }
    }
    this.intValueCache = cache;
  }

  private syncPowerState(state: Record<string, ESObject>): void {
    if (state['power'] !== undefined) {
      this.isPowerOn = Boolean(state['power']);
    } else if (state['powerState'] !== undefined) {
      this.isPowerOn = Boolean(state['powerState']);
    }
  }

  private syncIntCache(state: Record<string, ESObject>): void {
    if (!this.thingModel) {
      return;
    }
    const keys: string[] = Object.keys(state);
    for (const key of keys) {
      const prop: PropertyDef | undefined = this.thingModel.properties.find(p => p.id === key);
      if (prop && prop.type === PropertyType.INT && prop.rw === 'rw') {
        const newVal: ESObject = state[key];
        if (typeof newVal === 'number') {
          const numVal: number = newVal as number;
          // 值未变化时跳过，避免无谓的 @State 引用更新触发页面 re-render
          if (this.intValueCache[key] === numVal) {
            continue;
          }
          const newCache: Record<string, number> = {};
          const cacheKeys: string[] = Object.keys(this.intValueCache);
          for (let i: number = 0; i < cacheKeys.length; i++) {
            newCache[cacheKeys[i]] = this.intValueCache[cacheKeys[i]];
          }
          newCache[key] = numVal;
          this.intValueCache = newCache;
        }
      }
    }
  }

  /**
   * 渲染温度调节区域（AC 专属，放在开关下方）
   *
   * 离线时全部锁定；在线但关机时温度调节也锁定（仅电源可操作）。
   */
  @Builder RenderTemperature() {
    if (this.propBag) {
      Column() {
        Text('温度调节')
          .fontSize(14)
          .fontColor('#999')
          .padding({ left: 16, top: 12, bottom: 4 })

        Column() {
          Row() {
            Text('温度')
              .fontSize(14)
              .fontColor('#666666')
            Text(' (°C)')
              .fontSize(12)
              .fontColor('#999999')
          }
          .width('100%')
          .padding({ bottom: 4 })

          Row({ space: 16 }) {
            Row() {
              Button('-')
                .type(ButtonType.Circle)
                .fontSize(24)
                .width(44)
                .height(44)
                .backgroundColor('#F0F0F0')
                .fontColor('#333333')
                .enabled(this.isOnline && this.isPowerOn)
                .opacity(this.isOnline && this.isPowerOn ? 1 : 0.5)
                .onClick(() => {
                  const oldVal: number = this.currentTemperature;
                  const newVal: number = Math.max(16, oldVal - 1);
                  this.currentTemperature = newVal;
                  this.propBag!.set('temperature', newVal);
                  this.onPropertyChanged('temperature', newVal);
                })
            }
            .onClick(() => {
              if (!this.isOnline) {
                promptAction.showToast({ message: '设备已离线，无法操作', duration: 2000 });
                return;
              }
              if (!this.isPowerOn) {
                promptAction.showToast({ message: '设备未启动，无法操作', duration: 2000 });
              }
            })

            Text(`${this.currentTemperature}°C`)
              .fontSize(42)
              .fontWeight(FontWeight.Bold)
              .fontColor('#4488FF')
              .textAlign(TextAlign.Center)
              .layoutWeight(1)

            Row() {
              Button('+')
                .type(ButtonType.Circle)
                .fontSize(24)
                .width(44)
                .height(44)
                .backgroundColor('#F0F0F0')
                .fontColor('#333333')
                .enabled(this.isOnline && this.isPowerOn)
                .opacity(this.isOnline && this.isPowerOn ? 1 : 0.5)
                .onClick(() => {
                  const oldVal: number = this.currentTemperature;
                  const newVal: number = Math.min(30, oldVal + 1);
                  this.currentTemperature = newVal;
                  this.propBag!.set('temperature', newVal);
                  this.onPropertyChanged('temperature', newVal);
                })
            }
            .onClick(() => {
              if (!this.isOnline) {
                promptAction.showToast({ message: '设备已离线，无法操作', duration: 2000 });
                return;
              }
              if (!this.isPowerOn) {
                promptAction.showToast({ message: '设备未启动，无法操作', duration: 2000 });
              }
            })
          }
          .width('100%')
          .justifyContent(FlexAlign.Center)
          .padding({ top: 8, bottom: 8 })
        }
        .width('100%')
        .padding(8)
      }
      .width('100%')
    }
  }

  /**
   * 从 rangeGroup 中过滤掉 temperature（已在温度区域单独渲染）
   */
  private filterOutTemperatureDefs(defs: PropertyDef[]): PropertyDef[] {
    return defs.filter((d: PropertyDef) => d.id !== 'temperature');
  }

  private getIntCacheValue(def: PropertyDef): number {
    if (def.type === PropertyType.INT) {
      const cached: number = this.intValueCache[def.id];
      return cached !== undefined ? cached : 0;
    }
    return 0;
  }

  private hasIntCache(def: PropertyDef): boolean {
    if (def.type === PropertyType.INT) {
      return this.intValueCache[def.id] !== undefined;
    }
    return false;
  }

  private showEditDeviceDialog(): void {
    const dialogController = new CustomDialogController({
      builder: EditDeviceDialog({
        deviceId: this.deviceId,
        displayName: this.displayName,
        room: this.room,
        onSaved: () => {
          this.refreshDisplayInfo();
          dialogController.close();
        },
        onCancel: () => {
          dialogController.close();
        },
      }),
      autoCancel: true,
      alignment: DialogAlignment.Center,
      customStyle: true,
    });
    dialogController.open();
  }

  private refreshDisplayInfo(): void {
    const vm = DeviceViewModel.getInstance();
    const deviceData = vm.getDeviceViewData(this.deviceId);
    if (deviceData) {
      this.displayName = deviceData.displayName || this.deviceId;
      this.room = deviceData.room || '默认房间';
    }
  }

  // ============================================================
  // 设备删除
  // ============================================================

  private showDeleteConfirmDialog(): void {
    AlertDialog.show({
      title: '删除设备',
      message: `确定要删除设备 "${this.deviceId}" 吗？\n此操作将同步删除网关上的注册信息。`,
      autoCancel: true,
      alignment: DialogAlignment.Center,
      primaryButton: {
        value: '取消',
        action: () => {
        },
      },
      secondaryButton: {
        value: '删除',
        fontColor: '#FF4444',
        action: () => {
          this.deleteDevice();
        },
      },
    });
  }

  private async deleteDevice(): Promise<void> {
    try {
      await DeviceViewModel.getInstance().removeDevice(this.deviceId);
      promptAction.showToast({ message: `设备 "${this.deviceId}" 已删除`, duration: 2000 });
      router.back();
    } catch (err) {
      const msg = String(err);
      if (msg.includes('not supported in cloud mode')) {
        promptAction.showToast({ message: '云端模式下不支持删除设备，请连接局域网', duration: 2000 });
      } else {
        Logger.error(TAG, '删除设备失败');
        promptAction.showToast({ message: `删除失败: ${err}`, duration: 2000 });
      }
    }
  }
}
