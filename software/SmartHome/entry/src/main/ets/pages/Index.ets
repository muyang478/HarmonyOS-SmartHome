// ============================================================
// entry/pages/Index.ets
// 设备列表主页 — 所有设备卡片 + 统计概览 + 配网入口
//

//
// 核心功能:
//   1. 展示所有已注册设备的卡片列表（DeviceCard）
//   2. 顶部统计概览栏（StatsBar）：总数 / 在线 / 离线
//   3. "添加设备"按钮 → 设备扫描弹窗（DeviceScanDialog）→ 选设备 → 配网弹窗（ProvisionDialog）
//   4. 连接状态指示器（ConnectionIndicator）
//   5. 全局 Toast 通知（ToastManager）
//   6. 设置页入口
//
// 配网流程:
//   [+添加设备] → DeviceScanDialog (扫描 SmartHome_ 设备, 列表展示)
//     → 用户选择设备 → ProvisionDialog (WiFi 预填 + 配网进度)
//       → 成功 → 自动关闭 → 刷新设备列表
//
// 数据流:
//   DeviceViewModel.getAllDevices() → @State devices → DeviceCard 列表
//   WSS 推送 → EventHub → DeviceViewModel → PropertyBag → UI 自动刷新
// ============================================================

import { router } from '@kit.ArkUI';
import {
  EventHub,
  DeviceEvents,
  GatewayEvents,
  Logger,
} from 'common';
import { DeviceViewModel, DeviceViewData } from '../viewmodel/DeviceViewModel';
import { BLEViewModel } from '../viewmodel/BLEViewModel';
import { DeviceCard } from '../components/DeviceCard';
import { EditDeviceDialog } from '../components/EditDeviceDialog';
import { GatewayCard } from '../components/GatewayCard';
import { ToastManager } from '../components/ToastManager';
import { ProvisionDialog } from '../components/ProvisionDialog';
import promptAction from '@ohos.promptAction';

const TAG = 'Index';

@Entry
@Component
struct Index {
  /** 设备视图数据列表 */
  @State devices: DeviceViewData[] = [];
  /** 配网弹窗控制器 */
  provisionDialogController: CustomDialogController | null = null;
  /** 是否已完成初始同步 */
  @State isSynced: boolean = false;
  /** 设备操作 Sheet 显隐 */
  @State isSheetShow: boolean = false;
  /** 当前操作的目标设备 */
  private sheetDevice: DeviceViewData | null = null;

  /** EventHub 回调引用 */
  private listChangedCallback: ((data: ESObject) => void) | null = null;
  private notFoundCallback: ((data: ESObject) => void) | null = null;

  /** 网关发现状态 */
  @StorageLink('gatewayDiscoveryStatus') gatewayDiscoveryStatus: string = 'discovering';
  /** 连接状态 */
  @StorageLink('connectionStatus') connectionStatus: boolean = false;
  /** 网络模式 (LAN_PREFERRED / CLOUD_ACTIVE / OFFLINE) */
  @StorageLink('networkMode') networkMode: string = 'LAN_PREFERRED';

  /**
   * [v1.4] handleStateChanged 将设备标记为在线。
   * AboutAppear 中的 HTTP 拉取解决首次启动时 WSS 延迟。
   */
  aboutToAppear(): void {
    const hub = EventHub.getInstance();

    // 单一订阅 DEVICE_LIST_CHANGED：ViewModel 在所有内部状态更新完成后发出，
    // 消除 Index 与 ViewModel 双重订阅同一 WSS 事件的回调时序竞态。
    this.listChangedCallback = (_data: ESObject) => {
      this.refreshDeviceList();
    };
    hub.on(DeviceEvents.DEVICE_LIST_CHANGED, this.listChangedCallback);

    this.notFoundCallback = (_data: ESObject) => {
      this.gatewayDiscoveryStatus = 'not_found';
    };
    hub.on(GatewayEvents.NOT_FOUND, this.notFoundCallback);

    // 初始加载
    this.refreshDeviceList();

    // 若尚未同步，通过 HTTP 拉取作为 WSS INITIAL_SYNC 缺失时的降级方案。
    // 解决首次启动时 WSS 连接延迟导致设备列表长期显示离线的问题。
    const vm = DeviceViewModel.getInstance();
    if (!vm.isSynced()) {
      vm.refreshAllDevices();
    }
  }

  aboutToDisappear(): void {
    const hub = EventHub.getInstance();
    if (this.listChangedCallback) hub.off(DeviceEvents.DEVICE_LIST_CHANGED, this.listChangedCallback);
    if (this.notFoundCallback) hub.off(GatewayEvents.NOT_FOUND, this.notFoundCallback);
  }

  /**
   * 页面从后台切回前台时回调
   *
   * 解决 Index 隐藏时（如 DeviceDetailPage 在上层）设备状态变更后，
   * DeviceCard 的 @Prop isOnline 不刷新的问题。
   * navigateBack 返回 Index 时，ArkUI 可能复用上一次 build() 的渲染结果，
   * 即使 @State devices 数据已更新。onPageShow 强制同步设备列表。
   */
  onPageShow(): void {
    this.refreshDeviceList();
    // 若尚未同步，通过 HTTP 拉取作为 WSS INITIAL_SYNC 缺失时的降级方案。
    // 解决首次启动时 WSS 连接延迟导致设备列表长期显示离线的问题。
    const vm = DeviceViewModel.getInstance();
    if (!vm.isSynced()) {
      vm.refreshAllDevices();
    }
  }

  build() {
    Column() {
      // ---- 顶部导航栏 ----
      this.NavigationBar()

      // ---- Toast 管理器（全局通知） ----
      ToastManager()

      // ---- 主内容区 ----
      this.MainContent()
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#F5F5F5')
    .bindSheet($$this.isSheetShow, this.DeviceActionSheet(), {
      height: 240,
      showClose: false,
      dragBar: false,
      onDisappear: () => {
        this.sheetDevice = null;
      },
    })
  }

  // ============================================================
  // 主内容区
  // ============================================================

  @Builder MainContent() {
    // 网关状态区域（始终显示）
    GatewayCard()
      .margin({ top: 10, bottom: 10 })

    // 分隔条带（始终显示）
    Column() {
      Row() {
        Text('设备列表')
          .fontSize(13)
          .fontColor('#888888')
          .fontWeight(FontWeight.Medium)

        Blank()

        // 云端模式下隐藏添加设备按钮（BLE 配网需要局域网）
        if (this.networkMode !== 'CLOUD_ACTIVE') {
          Button() {
            Text('＋')
              .fontSize(17)
              .fontColor('#888888')
          }
          .backgroundColor(Color.Transparent)
          .width(32)
          .height(32)
          .borderRadius(16)
          .onClick(() => {
            router.pushUrl({ url: 'pages/DeviceScanPage' });
          })
        }
      }
      .width('100%')
      .padding({ left: 14, right: 10, top: 6, bottom: 6 })
      .backgroundColor('#FAFAFA')
      .borderRadius(6)
    }
    .width('100%')
    .padding({ left: 2, right: 2, top: 3, bottom: 5 })
    .backgroundColor('#E8E8E8')

    // 设备列表区域
    if (this.devices.length === 0) {
      this.EmptyDeviceHint()
    } else {
      this.DeviceItems()
    }
  }

  // ============================================================
  // 空设备提示
  // ============================================================

  @Builder EmptyDeviceHint() {
    Column() {
      Text('暂无设备')
        .fontSize(18)
        .fontColor('#999999')
        .padding({ top: 60 })

      Text('点击右上方+按钮添加您的智能设备')
        .fontSize(14)
        .fontColor('#CCCCCC')
        .padding({ top: 8 })

      if (!this.isSynced) {
        LoadingProgress()
          .width(28)
          .height(28)
          .color('#4A90D9')
          .padding({ top: 20 })

        if (this.gatewayDiscoveryStatus === 'not_found') {
          Text('未发现网关，请手动配置')
            .fontSize(12)
            .fontColor('#FF9800')
            .padding({ top: 8 })

          Button('手动配置')
            .fontSize(14)
            .fontColor('#4A90D9')
            .backgroundColor('#E3F2FD')
            .borderRadius(16)
            .height(32)
            .padding({ left: 16, right: 16 })
            .margin({ top: 12 })
            .onClick(() => {
              router.pushUrl({ url: 'pages/GatewayConfigPage' });
            })
        } else if (this.connectionStatus) {
          Text('正在加载设备...')
            .fontSize(12)
            .fontColor('#999999')
            .padding({ top: 8 })
        } else if (this.networkMode === 'PROBING_CLOUD') {
          Text('正在检测云端连接…')
            .fontSize(12)
            .fontColor('#FF9800')
            .padding({ top: 8 })
        } else {
          Text('正在连接网关...')
            .fontSize(12)
            .fontColor('#999999')
            .padding({ top: 8 })
        }
      }
    }
    .width('100%')
    .layoutWeight(1)
  }

  // ============================================================
  // 设备列表项
  // ============================================================

  @Builder DeviceItems() {
    List({ space: 8 }) {
      ForEach(this.devices, (device: DeviceViewData) => {
        ListItem() {
          DeviceCard({
            deviceId: device.info.deviceId,
            deviceType: device.info.deviceType,
            deviceName: device.displayName || device.info.deviceId,
            isOnline: device.info.online,
            deviceRoom: device.room || '',
          })
            .gesture(
              LongPressGesture({ repeat: false, duration: 600 })
                .onAction(() => {
                  this.sheetDevice = device;
                  this.isSheetShow = true;
                })
            )
        }
        .margin({ left: 16, right: 16 })
      }, (device: DeviceViewData) => `${device.info.deviceId}_o${device.info.online ? 1 : 0}_${device.displayName}_${device.room}`)
    }
    .layoutWeight(1)
    .padding({ top: 4, bottom: 8 })
    .scrollBar(BarState.Auto)
  }

  // ============================================================
  // 导航栏
  // ============================================================

  @Builder NavigationBar() {
    Row() {
      // 应用标题
      Text('智能家居')
        .fontSize(23)
        .fontWeight(FontWeight.Bold)
        .margin({ left: 16 })

      Blank()

      // 设置入口
      Button() {
        Text('⚙')
          .fontSize(20)
      }
      .backgroundColor(Color.Transparent)
      .width(40)
      .height(40)
      .margin({ left: 4, right: 4 })
      .onClick(() => {
        router.pushUrl({ url: 'pages/SettingsPage' });
      })
    }
    .width('100%')
    .height(70)
    .backgroundColor('#FFFFFF')
    .shadow({
      radius: 4,
      color: '#00000010',
      offsetX: 0,
      offsetY: 2,
    })
  }

  // ============================================================
  // 设备列表刷新
  // ============================================================

  /**
   * 从 DeviceViewModel 刷新设备列表 ViewData
   *
   * 在 EventHub 事件触发时调用（INITIAL_SYNC / STATE_CHANGED / STATUS_CHANGED）。
   *
   * [v1.4] handleStateChanged 将设备标记为在线。
   */
  private refreshDeviceList(): void {
    const vm = DeviceViewModel.getInstance();
    const all: DeviceViewData[] = vm.getAllDevices();

    // 创建浅拷贝快照（确保 @State 检测到 info 变更）
    const snapshot: DeviceViewData[] = [];
    for (let i = 0; i < all.length; i++) {
      snapshot.push({
        info: {
          deviceId: all[i].info.deviceId,
          deviceType: all[i].info.deviceType,
          online: all[i].info.online,
          lastUpdateTime: all[i].info.lastUpdateTime,
          state: all[i].info.state,
        },
        propertyBag: all[i].propertyBag,
        displayName: all[i].displayName,
        room: all[i].room,
      } as DeviceViewData);
    }
    this.devices = snapshot;
    this.isSynced = vm.isSynced();

    Logger.debug(TAG, `设备列表已刷新: ${this.devices.length} 台`);
  }

  // ============================================================
  // 设备操作 Sheet（底部抽屉）
  // ============================================================

  @Builder DeviceActionSheet() {
    Column() {
      Text(this.sheetDevice?.displayName || this.sheetDevice?.info.deviceId || '')
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .fontColor('#999999')
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')
        .textAlign(TextAlign.Center)
        .padding({ top: 20, bottom: 12, left: 16, right: 16 })

      Divider()
        .strokeWidth(0.5)
        .color('#E0E0E0')

      Button('编辑设备')
        .backgroundColor(Color.Transparent)
        .fontSize(18)
        .fontColor('#007AFF')
        .fontWeight(FontWeight.Normal)
        .width('100%')
        .height(52)
        .borderRadius(0)
        .onClick(() => {
          this.isSheetShow = false;
          const device = this.sheetDevice;
          if (device) {
            this.showEditDeviceDialog(device);
          }
        })

      Button('删除设备')
        .backgroundColor(Color.Transparent)
        .fontSize(18)
        .fontColor('#FF3B30')
        .fontWeight(FontWeight.Normal)
        .width('100%')
        .height(52)
        .borderRadius(0)
        .onClick(() => {
          this.isSheetShow = false;
          const device = this.sheetDevice;
          if (device) {
            this.showDeleteConfirmDialog(device.info.deviceId);
          }
        })

      Divider()
        .strokeWidth(8)
        .color('#F2F2F7')

      Button('取消')
        .backgroundColor(Color.Transparent)
        .fontSize(18)
        .fontColor('#007AFF')
        .fontWeight(FontWeight.Bold)
        .width('100%')
        .height(52)
        .borderRadius(0)
        .onClick(() => {
          this.isSheetShow = false;
        })
    }
    .width('100%')
    .backgroundColor(Color.White)
    .borderRadius({ topLeft: 14, topRight: 14 })
  }

  private showEditDeviceDialog(device: DeviceViewData): void {
    const dialogController = new CustomDialogController({
      builder: EditDeviceDialog({
        deviceId: device.info.deviceId,
        displayName: this.getEditDialogDefaultName(device),
        room: device.room || '默认房间',
        onSaved: () => {
          this.refreshDeviceList();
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

  /**
   * 编辑弹窗默认名称：用户自定义名优先，否则用中文名 + MAC 后缀
   */
  private getEditDialogDefaultName(device: DeviceViewData): string {
    const customName = device.displayName;
    if (customName && customName !== device.info.deviceId) {
      return customName;
    }
    const chineseName = this.getDeviceChineseName(device.info.deviceType);
    const macSuffix = this.extractMacFromDeviceId(device.info.deviceId);
    return macSuffix ? `${chineseName} (${macSuffix})` : chineseName;
  }

  private getDeviceChineseName(deviceType: string): string {
    switch (deviceType) {
      case 'light':          return '智能灯';
      case 'door':           return '智能门锁';
      case 'air_conditioner': return '智能空调';
      case 'temp_humidity':  return '温湿度传感器';
      default:               return deviceType;
    }
  }

  private extractMacFromDeviceId(deviceId: string): string {
    const lastIdx = deviceId.lastIndexOf('_');
    if (lastIdx < 0) return '';
    return deviceId.substring(lastIdx + 1).toUpperCase();
  }

  private showDeleteConfirmDialog(deviceId: string): void {
    AlertDialog.show({
      title: '删除设备',
      message: `确定要删除设备 "${deviceId}" 吗？\n此操作将同步删除网关上的注册信息。`,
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
          this.deleteDevice(deviceId);
        },
      },
    });
  }

  private async deleteDevice(deviceId: string): Promise<void> {
    try {
      await DeviceViewModel.getInstance().removeDevice(deviceId);
      this.refreshDeviceList();
      promptAction.showToast({ message: `设备 "${deviceId}" 已删除`, duration: 2000 });
    } catch (err) {
      Logger.error(TAG, '删除设备失败');
      promptAction.showToast({ message: `删除失败: ${err}`, duration: 2000 });
    }
  }

  // ============================================================
  // 配网弹窗
  // ============================================================

  /**
   * 打开配网弹窗（第二步：WiFi 输入 + 配网进度）
   */
  private openProvisionDialog(vm: BLEViewModel): void {
    this.provisionDialogController = new CustomDialogController({
      builder: ProvisionDialog({ viewModel: vm, onClosed: () => {
        this.refreshDeviceList();
      } }),
      autoCancel: false,
      alignment: DialogAlignment.Center,
      customStyle: true,
    });
    this.provisionDialogController.open();
  }
}
