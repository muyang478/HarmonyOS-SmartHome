
// ============================================================
// entry/src/main/ets/viewmodel/DeviceViewModel.ets
// 设备视图模型 —— ViewModel 与 View 的状态桥梁
//

//
// 核心职责:
//   1. 持有所有设备的 PropertyBag 映射表
//   2. 订阅 EventHub，接收 WSS 推送并更新对应 PropertyBag
//   3. 封装设备控制指令 (sendAction)，调用 NetworkService
//   4. 向 View 层暴露设备列表、单个设备的 PropertyBag
//
// 数据流:
//   ┌── WSS 推送 ──────────────────────────────────────────┐
//   │  WebSocketService → WSSEventHandler → EventHub.emit   │
//   │       ↓                                              │
//   │  DeviceViewModel (订阅 EventHub)                      │
//   │       ↓                                              │
//   │  PropertyBag.batchUpdate() / 更新 online 状态         │
//   │       ↓                                              │
//   │  @Observed 机制 → View 层自动刷新                     │
//   └──────────────────────────────────────────────────────┘
//
//   ┌── 用户操作 ──────────────────────────────────────────┐
//   │  View 组件 → DeviceViewModel.sendAction()             │
//   │       ↓                                              │
//   │  NetworkService.post(action) → 网关 → ESP32           │
//   │       ↓                                              │
//   │  网关通过 WSS 推送状态变更 → 回到上述 WSS 推送流程     │
//   └──────────────────────────────────────────────────────┘
// ============================================================

import {
  DeviceInfo,
  DeviceListResponse,
  ApiResponse,
  NetworkService,
  ApiEndpoints,
  PropertyBag,
  PropertyDef,
  PropertyType,
  ThingModelRegistry,
  ThingModelDef,
  EventHub,
  DeviceEvents,
  GlobalEvents,
  CloudEvents,
  CloudNetworkModeChangedData,
  DeviceStateChangedData,
  DeviceStatusChangedData,
  DeviceInitialSyncData,
  DeviceRegisteredData,
  DeviceUpdatedData,
  DeviceRepository,
  Logger,
  NetworkMode,
  CloudDeviceState,
  CloudApiService,
  WebSocketService,
} from 'common';

const TAG = 'DeviceViewModel';

/**
 * 设备视图数据
 *
 * 包含设备基础信息及其属性状态快照。
 */
export interface DeviceViewData {
  /** 设备基础信息 (deviceId, deviceType, online, lastUpdateTime) */
  info: DeviceInfo;
  /** 属性状态快照 (可观察，变更自动触发 UI 刷新) */
  propertyBag: PropertyBag;
  /** 用户自定义显示名称 */
  displayName: string;
  /** 所在房间 */
  room: string;
}

export class DeviceViewModel {
  private static instance: DeviceViewModel;

  /**
   * 设备视图数据映射: deviceId → DeviceViewData
   */
  private devices: Map<string, DeviceViewData> = new Map();

  /**
   * 是否已完成初始同步
   */
  private synced: boolean = false;

  /**
   * 待处理操作跟踪: deviceId → 正在传输中的属性 ID 集合
   *
   * 用于防止 WSS 推送在处理 HTTP 请求期间覆盖用户乐观更新的属性值。
   * sendAction 在发起 HTTP 请求前注册已变更的属性键，
   * handleStateChanged 在 batchUpdate 时跳过这些待处理属性，
   * HTTP 响应到达后（无论成功或失败）在 finally 中清除。
   */
  private pendingActions: Map<string, Set<string>> = new Map();

  /**
   * 云端命令保护窗口: deviceId → propId → 保护截止时间戳 (ms)
   *
   * IoTDA 命令是异步执行，影子更新存在滞后。命令下发后的数秒内，
   * 影子仍可能返回旧值，若直接 batchUpdate 会覆盖用户的乐观更新
   * （按钮跳回）。此表记录正在保护中的属性及其截止时间，
   * refreshFromCloud 在截止前跳过这些属性；过期后自动清理并
   * 允许影子正常生效（命令真正执行完成，或失败后如实回退）。
   */
  private cloudCommandProtect: Map<string, Record<string, number>> = new Map();

  /**
   * EventHub 回调引用 (用于取消订阅)
   */
  private stateChangedCallback: ((data: ESObject) => void) | null = null;
  private statusChangedCallback: ((data: ESObject) => void) | null = null;
  private initialSyncCallback: ((data: ESObject) => void) | null = null;
  private registeredCallback: ((data: ESObject) => void) | null = null;
  private updatedCallback: ((data: ESObject) => void) | null = null;
  private connectionCallback: ((data: ESObject) => void) | null = null;
  private modeChangedCallback: ((data: ESObject) => void) | null = null;

  /**
   * 当前网络模式（LAN / Cloud / Offline）
   */
  private networkMode: NetworkMode = NetworkMode.LAN_PREFERRED;

  /**
   * 云端影子轮询定时器
   */
  private cloudPollTimer: number | null = null;
  private cloudRefreshPending: boolean = false;
  private readonly CLOUD_POLL_INTERVAL_MS: number = 3000;

  /**
   * 云端命令保护时长 (ms)：命令下发后保护期间内忽略影子对同属性的覆盖。
   * 需覆盖 sendAction 的 2 秒快速刷新 + 至少一轮 3 秒轮询，
   * 取 6 秒给 IoTDA 影子留足更新余量。
   */
  private static readonly CLOUD_COMMAND_PROTECT_MS: number = 6000;

  /**
   * HTTP 拉取防抖：避免短时间内重复请求 /api/v1/devices
   * 必须小于 CLOUD_POLL_INTERVAL_MS，否则 3 秒轮询会被 5 秒防抖拦截。
   */
  private lastRefreshTime: number = 0;
  private readonly REFRESH_DEBOUNCE_MS: number = 2500;

  private constructor() {
    // 私有构造函数，确保单例
  }

  // ============================================================
  // 单例
  // ============================================================

  static getInstance(): DeviceViewModel {
    if (!DeviceViewModel.instance) {
      DeviceViewModel.instance = new DeviceViewModel();
    }
    return DeviceViewModel.instance;
  }

  // ============================================================
  // 生命周期: 初始化 / 销毁
  // ============================================================

  /**
   * 初始化 ViewModel，订阅 EventHub 事件
   *
   * 在 EntryAbility.onCreate() 中调用，确保在 WebSocketService 连接前完成订阅。
   */
  init(): void {
    if (this.synced) {
      Logger.warn(TAG, '已初始化，跳过重复 init');
      return;
    }

    const hub: EventHub = EventHub.getInstance();

    // 1. INITIAL_SYNC: 全量设备列表
    this.initialSyncCallback = (data: ESObject) => {
      const payload = data as DeviceInitialSyncData;
      this.handleInitialSync(payload.devices || []);
    };
    hub.on(DeviceEvents.INITIAL_SYNC, this.initialSyncCallback);

    // 2. STATE_CHANGED: 设备状态变更
    this.stateChangedCallback = (data: ESObject) => {
      const payload = data as DeviceStateChangedData;
      this.handleStateChanged(payload);
    };
    hub.on(DeviceEvents.STATE_CHANGED, this.stateChangedCallback);

    // 3. STATUS_CHANGED: 设备上下线
    this.statusChangedCallback = (data: ESObject) => {
      const payload = data as DeviceStatusChangedData;
      this.handleStatusChanged(payload);
    };
    hub.on(DeviceEvents.STATUS_CHANGED, this.statusChangedCallback);

    // 4. REGISTERED: 新设备注册
    this.registeredCallback = (data: ESObject) => {
      const payload = data as DeviceRegisteredData;
      this.handleDeviceRegistered(payload.deviceId);
    };
    hub.on(DeviceEvents.REGISTERED, this.registeredCallback);

    // 5. UPDATED: 设备信息更新（displayName / room）
    this.updatedCallback = (data: ESObject) => {
      const payload = data as DeviceUpdatedData;
      this.handleDeviceUpdated(payload);
    };
    hub.on(DeviceEvents.UPDATED, this.updatedCallback);

    // 6. CONNECTION: WSS 连接状态变更。仅在 LAN 模式下受 WSS 断开影响；
    //    云端模式下 WSS 自然断开，不应重置 synced 或触发 HTTP 降级。
    this.connectionCallback = (data: ESObject) => {
      const connected: boolean = (data as Record<string, boolean>)['connected'] ?? false;
      if (!connected && this.networkMode !== NetworkMode.CLOUD_ACTIVE) {
        this.synced = false;
        Logger.info(TAG, 'WSS 断开，重置 synced，启用 HTTP 降级');
      }
    };
    hub.on(GlobalEvents.CONNECTION, this.connectionCallback);

    // 7. NETWORK_MODE_CHANGED: 网络模式切换 (LAN ↔ Cloud)
    this.modeChangedCallback = (data: ESObject) => {
      const payload = data as CloudNetworkModeChangedData;
      this.handleNetworkModeChanged(payload.mode as NetworkMode);
    };
    hub.on(CloudEvents.NETWORK_MODE_CHANGED, this.modeChangedCallback);

    Logger.info(TAG, '已订阅 EventHub 事件');
  }

  /**
   * 销毁 ViewModel，取消所有 EventHub 订阅
   *
   * 在应用退出或重置状态时调用。
   */
  destroy(): void {
    const hub: EventHub = EventHub.getInstance();

    if (this.initialSyncCallback) {
      hub.off(DeviceEvents.INITIAL_SYNC, this.initialSyncCallback);
    }
    if (this.stateChangedCallback) {
      hub.off(DeviceEvents.STATE_CHANGED, this.stateChangedCallback);
    }
    if (this.statusChangedCallback) {
      hub.off(DeviceEvents.STATUS_CHANGED, this.statusChangedCallback);
    }
    if (this.registeredCallback) {
      hub.off(DeviceEvents.REGISTERED, this.registeredCallback);
    }
    if (this.updatedCallback) {
      hub.off(DeviceEvents.UPDATED, this.updatedCallback);
    }
    if (this.connectionCallback) {
      hub.off(GlobalEvents.CONNECTION, this.connectionCallback);
    }
    if (this.modeChangedCallback) {
      hub.off(CloudEvents.NETWORK_MODE_CHANGED, this.modeChangedCallback);
    }

    this.stopCloudPolling();
    this.cloudCommandProtect.clear();

    this.devices.clear();
    this.synced = false;

    Logger.info(TAG, '已取消 EventHub 订阅并清理设备数据');
  }

  // ============================================================
  // 事件处理 (私有)
  // ============================================================

  /**
   * 处理 INITIAL_SYNC: 合并设备列表（保留已有在线状态）
   *
   * 关键设计：WSS 重连后网关切 INITIAL_SYNC 中的 online 字段可能过期。
   * 因此不清空已有设备，而是保留已确定的 online 状态。
   */
  handleInitialSync(devices: DeviceInfo[]): void {
    Logger.info(TAG, `初始同步: ${devices.length} 台设备 (已有 ${this.devices.size} 台)`);

    // 若网关同步列表为空且本地已有缓存设备，保持现有数据不变。
    if (devices.length === 0 && this.devices.size > 0) {
      Logger.info(TAG, 'INITIAL_SYNC 为空，保留本地缓存设备');
      this.synced = true;
      this.notifyListChanged();
      return;
    }

    const registry: ThingModelRegistry = ThingModelRegistry.getInstance();

    for (const deviceInfo of devices) {
      if (DeviceRepository.getInstance().isDeleted(deviceInfo.deviceId)) {
        Logger.warn(TAG, 'INITIAL_SYNC');
        continue;
      }

      const existing = this.devices.get(deviceInfo.deviceId);

      if (existing) {
        // 更新 state 和设备类型信息。
        if (deviceInfo.state) {
          existing.propertyBag.batchUpdate(deviceInfo.state);
        }
        // 信任 INITIAL_SYNC 的在线信号；忽略其离线信号（WSS 重连时快照可能过期）。
        // STATUS_CHANGED 才是离线状态的权威来源。
        if (deviceInfo.online) {
          existing.info.online = true;
        }
        existing.info.lastUpdateTime = Math.max(
          existing.info.lastUpdateTime,
          deviceInfo.lastUpdateTime || 0
        );
      } else {
        // 新设备：创建完整条目
        const bag: PropertyBag = new PropertyBag();
        const tslDef: ThingModelDef = registry.getModel(deviceInfo.deviceType);
        bag.init(tslDef.properties, deviceInfo.state);

        const info: DeviceInfo = {
          deviceId: deviceInfo.deviceId,
          deviceType: deviceInfo.deviceType,
          online: deviceInfo.online,
          lastUpdateTime: deviceInfo.lastUpdateTime || Date.now(),
          state: deviceInfo.state,
        };
        this.devices.set(deviceInfo.deviceId, {
          info: info,
          propertyBag: bag,
          displayName: this.getDisplayInfo(deviceInfo.deviceId, 'displayName', deviceInfo.deviceId),
          room: this.getDisplayInfo(deviceInfo.deviceId, 'room', '默认房间'),
        });
      }
    }

    DeviceRepository.getInstance().syncFromGateway(devices);

    this.synced = true;
    this.notifyListChanged();
  }

  /**
   * 处理 STATE_CHANGED: 更新指定设备的 PropertyBag
   *
   * 若设备不在本地列表中（新配网），先创建条目。
   * 若设备已被用户删除（不在 DeviceRepository 中），静默忽略。
   *
   * [v1.4] WSS STATE_CHANGED→在线，STATUS_CHANGED→离线。
   */
  handleStateChanged(data: DeviceStateChangedData): void {
    const deviceId = data.deviceId;
    const state = data.state || {};
    const updateTime = data.updateTime;
    let deviceData = this.devices.get(deviceId);
    if (!deviceData) {
      // 防御性检查：若设备已被用户删除，不自动创建
      if (DeviceRepository.getInstance().isDeleted(deviceId)) {
        Logger.warn(TAG, 'STATE_CHANGED');
        return;
      }
      Logger.info(TAG, 'STATE_CHANGED');
      const deviceType = this.inferDeviceType(deviceId);
      const bag = new PropertyBag();
      const registry = ThingModelRegistry.getInstance();
      const tslDef = registry.getModel(deviceType);
      bag.init(tslDef.properties, {});
      deviceData = {
        info: {
          deviceId: deviceId,
          deviceType: deviceType,
          online: true,    // WSS 推送状态说明设备已在线
          lastUpdateTime: Date.now(),
          state: {},
        },
        propertyBag: bag,
        displayName: this.getDisplayInfo(deviceId, 'displayName', deviceId),
        room: this.getDisplayInfo(deviceId, 'room', '默认房间'),
      };
      this.devices.set(deviceId, deviceData);
    }

    // 设备能通过 WSS 推送状态，说明它在线。
    if (!deviceData.info.online) {
      deviceData.info.online = true;
    }

    // 过滤掉待处理属性：防止 WSS 推送覆盖正在进行的乐观更新
    const pendingSet = this.pendingActions.get(deviceId);
    let filteredState: Record<string, ESObject> = state;
    if (pendingSet && pendingSet.size > 0) {
      filteredState = {};
      let skippedCount = 0;
      for (const key of Object.keys(state)) {
        if (!pendingSet.has(key)) {
          filteredState[key] = state[key];
        } else {
          skippedCount++;
        }
      }
      if (skippedCount > 0) {
        Logger.debug(TAG,
          'STATE_CHANGED');
      }
    }

    deviceData.propertyBag.batchUpdate(filteredState);
    if (updateTime) {
      deviceData.info.lastUpdateTime = updateTime;
    }
    // 持久化最新状态到本地缓存
    DeviceRepository.getInstance().updateDeviceState(deviceId, deviceData.propertyBag.toObject());

    Logger.debug(TAG, '状态已更新');
    this.notifyListChanged();
  }

  /**
   * 处理 STATUS_CHANGED: 更新设备在线状态
   *
   * 若设备不在本地设备列表中（如新配网设备），先创建占位条目，
   * 后续 INITIAL_SYNC 或 HTTP 拉取会补全完整信息。
   *
   * [v1.4] handleStateChanged 标记在线，STATUS_CHANGED 离线。
   */
  handleStatusChanged(data: DeviceStatusChangedData): void {
    const deviceId = data.deviceId;
    const online = data.online;
    const reason = data.reason;
    const updateTime = data.updateTime;

    let deviceData = this.devices.get(deviceId);
    if (!deviceData) {
      // 防御性检查：若设备已被用户删除，不自动创建
      if (DeviceRepository.getInstance().isDeleted(deviceId)) {
        Logger.warn(TAG, 'STATUS_CHANGED');
        return;
      }

      // 配网刚完成的新设备：创建设备条目（信息不完整，后续 INITIAL_SYNC 补全）
      Logger.info(TAG, 'STATUS_CHANGED');
      const deviceType = this.inferDeviceType(deviceId);
      const bag = new PropertyBag();
      const registry = ThingModelRegistry.getInstance();
      const tslDef = registry.getModel(deviceType);
      bag.init(tslDef.properties, {});
      deviceData = {
        info: {
          deviceId: deviceId,
          deviceType: deviceType,
          online: online,  // 使用 STATUS_CHANGED 的 online 值
          lastUpdateTime: updateTime || Date.now(),
          state: {},
        },
        propertyBag: bag,
        displayName: this.getDisplayInfo(deviceId, 'displayName', deviceId),
        room: this.getDisplayInfo(deviceId, 'room', '默认房间'),
      };
      this.devices.set(deviceId, deviceData);
    }

    if (updateTime) {
      deviceData.info.lastUpdateTime = updateTime;
    }

    deviceData.info.online = online;

    const statusText = online ? '在线' : `离线${reason ? ` (${reason})` : ''}`;
    Logger.info(TAG, '设备不存在于 ViewModel 中');
    this.notifyListChanged();
  }

  /**
   * 根据 deviceId 推断设备类型
   */
  private inferDeviceType(deviceId: string): string {
    if (deviceId.startsWith('light')) return 'light';
    if (deviceId.startsWith('door')) return 'door';
    if (deviceId.startsWith('air_conditioner')) return 'air_conditioner';
    if (deviceId.startsWith('temp')) return 'temp_humidity';
    return 'unknown';
  }

  /**
   * 处理 REGISTERED: 新设备注册（暂存，等待后续 INITIAL_SYNC 或 STATUS_CHANGED 补全）
   *
   * [v1.4] handleStateChanged 补全新设备并标记在线。
   */
  private handleDeviceRegistered(deviceId: string): void {
    Logger.info(TAG, '新设备注册');

    // 若设备尚不在列表中，主动创建占位条目，
    // 后续 STATUS_CHANGED / INITIAL_SYNC 会补全信息
    if (!this.devices.has(deviceId)) {
      const deviceType = this.inferDeviceType(deviceId);
      const bag = new PropertyBag();
      const registry = ThingModelRegistry.getInstance();
      const tslDef = registry.getModel(deviceType);
      bag.init(tslDef.properties, {});
      this.devices.set(deviceId, {
        info: {
          deviceId: deviceId,
          deviceType: deviceType,
          online: false,
          lastUpdateTime: Date.now(),
          state: {},
        },
        propertyBag: bag,
        displayName: this.getDisplayInfo(deviceId, 'displayName', deviceId),
        room: this.getDisplayInfo(deviceId, 'room', '默认房间'),
      });
      Logger.info(TAG, '已创建设备记录');
      this.notifyListChanged();
    }
  }

  // ============================================================
  // 公开查询方法 (供 View 层调用)
  // ============================================================

  /**
   * 获取指定设备的 PropertyBag
   *
   * @param deviceId 设备 ID
   * @returns PropertyBag；未找到返回 undefined
   */
  getDeviceBag(deviceId: string): PropertyBag | undefined {
    return this.devices.get(deviceId)?.propertyBag;
  }

  /**
   * 获取指定设备的视图数据
   *
   * @param deviceId 设备 ID
   * @returns DeviceViewData；未找到返回 undefined
   */
  getDeviceViewData(deviceId: string): DeviceViewData | undefined {
    return this.devices.get(deviceId);
  }

  /**
   * 获取所有设备的视图数据
   *
   * @returns DeviceViewData 数组
   */
  getAllDevices(): DeviceViewData[] {
    const result: DeviceViewData[] = [];
    this.devices.forEach((data: DeviceViewData) => {
      result.push(data);
    });
    return result;
  }

  /**
   * 获取所有设备 ID 列表
   */
  getDeviceIds(): string[] {
    const result: string[] = [];
    this.devices.forEach((_: DeviceViewData, key: string) => {
      result.push(key);
    });
    return result;
  }

  /**
   * 获取设备数量
   */
  getDeviceCount(): number {
    return this.devices.size;
  }

  /**
   * 是否已完成初始同步
   */
  isSynced(): boolean {
    return this.synced;
  }

  /**
   * 判断设备是否已加载
   */
  hasDevice(deviceId: string): boolean {
    return this.devices.has(deviceId);
  }

  // ============================================================
  // 设备控制 (供 View 层调用)
  // ============================================================

  /**
   * 下发设备控制指令
   *
   * 调用 NetworkService 发送 HTTP POST 请求至网关，
   * 网关再通过 MQTTS 转发至 ESP32 设备。
   *
   * @param deviceId 设备 ID
   * @param action   动作名，如 "set_power"、"set_ac"
   * @param params   参数对象 (camelCase)
   * @returns Promise<ApiResponse>
   *
   * 示例:
   *   const vm = DeviceViewModel.getInstance();
   *   await vm.sendAction('light_01', 'set_power', { powerState: 1 });
   */
  async sendAction(deviceId: string, action: string, params: Record<string, ESObject>): Promise<void> {
    const deviceData = this.devices.get(deviceId);
    if (!deviceData) {
      throw new Error(`设备 "${deviceId}" 不存在`);
    }

    // 云端模式下跳过在线检查：IoTDA 异步命令不要求设备在线，
    // 且 IoTDA 产品模型 service_id 为中文，属性上报可能不更新影子中的在线状态。
    if (!deviceData.info.online && this.networkMode !== NetworkMode.CLOUD_ACTIVE) {
      throw new Error('设备已离线，无法发送指令');
    }

    Logger.info(TAG, '发送控制指令');

    // 注册待处理属性：防止同期的 WSS 推送覆盖乐观更新
    let pendingSet = this.pendingActions.get(deviceId);
    if (!pendingSet) {
      pendingSet = new Set<string>();
      this.pendingActions.set(deviceId, pendingSet);
    }
    for (const key of Object.keys(params)) {
      pendingSet.add(key);
    }

    try {
      if (this.networkMode === NetworkMode.CLOUD_ACTIVE) {
        // 云端模式：通过 IoTDA REST API 下发命令（异步，无 ACK）
        await CloudApiService.getInstance().sendCommand(deviceId, action, params);
        // 影子更新滞后：命令下发后一段时间内保护这些属性，
        // 防止轮询/快速刷新用旧影子覆盖用户的乐观更新。
        const now: number = Date.now();
        let protectMap = this.cloudCommandProtect.get(deviceId);
        if (!protectMap) {
          protectMap = {};
          this.cloudCommandProtect.set(deviceId, protectMap);
        }
        for (const key of Object.keys(params)) {
          protectMap[key] = now + DeviceViewModel.CLOUD_COMMAND_PROTECT_MS;
        }
        // 2 秒后触发快速影子刷新，获取命令执行结果
        setTimeout(() => {
          this.refreshAllDevices();
        }, 2000);
      } else {
        // LAN 模式：直接 HTTP POST 至网关
        await NetworkService.getInstance().post(
          ApiEndpoints.deviceAction(deviceId),
          { action: action, params: params }
        );
      }
    } finally {
      // 清理待处理属性（无论成功或失败）
      const set = this.pendingActions.get(deviceId);
      if (set) {
        for (const key of Object.keys(params)) {
          set.delete(key);
        }
        if (set.size === 0) {
          this.pendingActions.delete(deviceId);
        }
      }
      // 清理云端命令保护窗口（进入保护的同一时刻清空过期条目）
      if (this.networkMode === NetworkMode.CLOUD_ACTIVE) {
        const protectMap = this.cloudCommandProtect.get(deviceId);
        if (protectMap) {
          const now: number = Date.now();
          let remaining = false;
          const keys: string[] = Object.keys(protectMap);
          for (let i = 0; i < keys.length; i++) {
            if (protectMap[keys[i]] > now) {
              remaining = true;
              break;
            }
          }
          if (!remaining) {
            this.cloudCommandProtect.delete(deviceId);
          } else {
            // ArkTS 不支持 delete，构建新对象替换过期的旧条目
            const newMap: Record<string, number> = {};
            for (let i = 0; i < keys.length; i++) {
              if (protectMap[keys[i]] > now) {
                newMap[keys[i]] = protectMap[keys[i]];
              }
            }
            this.cloudCommandProtect.set(deviceId, newMap);
          }
        }
      }
    }
  }

  // ============================================================
  // 数据刷新 (可选的 HTTP 拉取)
  // ============================================================

  /**
   * 通过 HTTP 拉取全量设备列表并同步
   *
   * 前台恢复时调用，作为 WSS 重连期间的降级方案。
   * 保留 synced 检查：WSS 已连接且已同步时不重复拉取。
   */
  async refreshAllDevices(): Promise<void> {
    // 防抖：5 秒内不重复拉取
    const now = Date.now();
    if (now - this.lastRefreshTime < this.REFRESH_DEBOUNCE_MS) {
      Logger.debug(TAG, 'HTTP 拉取已防跳，跳过 refreshAllDevices');
      return;
    }
    this.lastRefreshTime = now;

    // 云端模式：通过 IoTDA REST API 拉取
    if (this.networkMode === NetworkMode.CLOUD_ACTIVE) {
      await this.refreshFromCloud();
      return;
    }

    // LAN 模式：WSS 已同步时跳过 HTTP 降级
    if (this.synced) {
      Logger.info(TAG, 'WSS 已同步，跳过 HTTP 降级');
      return;
    }

    try {
      const response: ApiResponse<DeviceListResponse> = await NetworkService.getInstance().get<DeviceListResponse>(
        ApiEndpoints.DEVICES
      );

      if (response.code === 200 && response.data) {
        const data: DeviceListResponse = response.data;
        if (data.list) {
          this.handleInitialSync(data.list);
          // HTTP 路径通知 UI 刷新
          EventHub.getInstance().emit(DeviceEvents.INITIAL_SYNC, {
            devices: data.list,
          } as DeviceInitialSyncData);
          Logger.info(TAG, `HTTP 全量刷新: ${data.list.length} 台设备`);
        }
      }
    } catch (err) {
      Logger.error(TAG, 'HTTP 全量刷新失败');
    }
  }

  // ============================================================
  // 本地缓存
  // ============================================================

  /**
   * 从本地缓存加载已配网设备列表
   *
   * 启动时调用，先展示缓存的设备卡片（online=false），
   * 后续 WSS STATUS_CHANGED / STATE_CHANGED 推送会更新在线状态。
   */
  loadFromLocalCache(): void {
    const repo = DeviceRepository.getInstance();
    const cached = repo.getAll();

    if (cached.length === 0) {
      Logger.info(TAG, '本地缓存为空，等待网关同步');
      return;
    }

    const registry: ThingModelRegistry = ThingModelRegistry.getInstance();

    for (let i = 0; i < cached.length; i++) {
      const entry = cached[i];
      if (this.devices.has(entry.deviceId)) {
        continue;
      }

      const bag: PropertyBag = new PropertyBag();
      const tslDef: ThingModelDef = registry.getModel(entry.deviceType);
      bag.init(tslDef.properties, entry.state || {});

      this.devices.set(entry.deviceId, {
        info: {
          deviceId: entry.deviceId,
          deviceType: entry.deviceType,
          online: false,  // 暂标记为离线，等待 STATUS_CHANGED 更新
          lastUpdateTime: entry.lastSeenAt,
          state: {},
        },
        propertyBag: bag,
        displayName: entry.displayName || entry.deviceId,
        room: entry.room || '默认房间',
      });
    }

    Logger.info(TAG, `从本地缓存加载了 ${this.devices.size} 台设备`);
    if (cached.length > 0) {
      this.notifyListChanged();
    }
  }

  // ============================================================
  // 设备删除
  // ============================================================

  /**
   * 删除设备（同步删除网关注册信息 + 本地缓存）
   *
   * @param deviceId 设备 ID
   */
  async removeDevice(deviceId: string): Promise<void> {
    if (this.networkMode === NetworkMode.CLOUD_ACTIVE) {
      throw new Error('Device deletion is not supported in cloud mode. Please connect to LAN.');
    }

    Logger.info(TAG, '正在删除设备');

    // 1. 通知网关删除设备注册信息
    try {
      await NetworkService.getInstance().delete(
        ApiEndpoints.deviceDelete(deviceId)
      );
      Logger.info(TAG, '网关侧设备已删除');
    } catch (err) {
      Logger.warn(TAG, '网关删除失败（可能网关不可达）');
      // 继续删除本地缓存，不阻塞用户操作
    }

    // 2. 从本地缓存删除
    DeviceRepository.getInstance().remove(deviceId);

    // 3. 从内存设备列表移除
    this.devices.delete(deviceId);

    // 4. 通知 UI 刷新
    EventHub.getInstance().emit(DeviceEvents.REMOVED, {
      deviceId: deviceId,
    });
    this.notifyListChanged();

    Logger.info(TAG, '设备已删除');
  }

  // ============================================================
  // 云端模式
  // ============================================================

  /**
   * 处理网络模式切换
   */
  private handleNetworkModeChanged(newMode: NetworkMode): void {
    const previousMode = this.networkMode;
    this.networkMode = newMode;
    Logger.info(TAG, `网络模式切换: ${previousMode} → ${newMode}`);

    if (newMode === NetworkMode.CLOUD_ACTIVE) {
      this.startCloudPolling();
      this.refreshAllDevices();
    } else if (newMode === NetworkMode.LAN_PREFERRED) {
      this.stopCloudPolling();
      this.cloudCommandProtect.clear();
      this.synced = false;
      // 仅当 WSS 尚未连接时才触发重连，避免拆除健康连接的虚假 offline 窗口
      if (!WebSocketService.getInstance().isConnected()) {
        const wssUrl = AppStorage.get<string>('gatewayWSSUrl');
        if (wssUrl) {
          WebSocketService.getInstance().reconnect(wssUrl);
        }
      } else {
        // WSS 已连接但 transitionTo 已将 connectionStatus 重置为 false，
        // 而 WSS open 回调不会再次触发，需手动恢复为 true
        try {
          AppStorage.set('connectionStatus', true);
        } catch (_e) {
          // 静默降级
        }
      }
      this.refreshAllDevices();
    } else if (newMode === NetworkMode.PROBING_CLOUD) {
      // LAN 已不可达，正在检测云端——标记所有设备离线并锁定操作入口，
      // 避免用户在过渡期间发起必失败的网络请求。
      this.stopCloudPolling();
      this.synced = false;
      this.markAllDevicesOffline();
    } else if (newMode === NetworkMode.OFFLINE) {
      this.stopCloudPolling();
      this.synced = false;
      this.markAllDevicesOffline();
    }
  }

  /**
   * 从 IoTDA 云端刷新所有设备
   */
  private async refreshFromCloud(): Promise<void> {
    if (this.cloudRefreshPending) {
      return;
    }
    this.cloudRefreshPending = true;

    try {
      const cloudApi = CloudApiService.getInstance();
      const devices = await cloudApi.listDevices();

      Logger.info(TAG, `云端刷新: ${devices.length} 台设备`);

      const registry = ThingModelRegistry.getInstance();
      let updatedCount = 0;

      for (const iotdaDevice of devices) {
        const deviceId = iotdaDevice.device_id;
        const deviceType = this.inferDeviceType(deviceId);

        // 跳过网关自身和非设备条目
        if (deviceType === 'unknown' || DeviceRepository.getInstance().isDeleted(deviceId)) {
          continue;
        }

        try {
          const shadow: CloudDeviceState = await cloudApi.getDeviceShadow(deviceId);

          const existing = this.devices.get(deviceId);
          if (existing) {
            // 对比影子数据与当前缓存：仅在有实际变化时才触发 UI 重建。
            // 云端模式下影子每 8 秒轮询一次，若每次都无条件 batchUpdate +
            // emit STATE_CHANGED，会触发 DeviceDetailPage.refreshToken++ 导致
            // 整个组件树重建，正在编辑的 TextInput 会失焦 → 键盘反复收缩。
            // 命令执行期间先过滤掉这些属性，防止 IoTDA 影子滞后返回旧值
            // 覆盖用户的乐观更新。pendingActions 覆盖 HTTP 在途期间，
            // cloudCommandProtect 覆盖命令下发后的影子更新滞后期
            //（异步命令无 ACK，影子可能延迟生效）。
            const pendingSet = this.pendingActions.get(deviceId);
            const protectMap = this.cloudCommandProtect.get(deviceId);
            const now: number = Date.now();
            let shadowState: Record<string, ESObject> = shadow.state;
            if ((pendingSet && pendingSet.size > 0) || protectMap) {
              shadowState = {};
              for (const key of Object.keys(shadow.state)) {
                const inPending: boolean = pendingSet ? pendingSet.has(key) : false;
                const deadline: number = protectMap ? protectMap[key] : 0;
                const inProtect: boolean = deadline > now;
                if (!inPending && !inProtect) {
                  shadowState[key] = shadow.state[key];
                }
              }
            }
            const changed: boolean = this.hasStateChanged(existing.propertyBag, shadowState);
            existing.propertyBag.batchUpdate(shadowState);
            existing.info.online = shadow.online;
            existing.info.lastUpdateTime = Date.now();
            if (changed) {
              // 发射 STATE_CHANGED 事件，触发 DeviceDetailPage.refreshToken++
              // 确保 ForEach key 变化 → UI 重新渲染只读属性（温度/湿度等）
              EventHub.getInstance().emit(DeviceEvents.STATE_CHANGED, {
                deviceId: deviceId,
                state: shadowState,
                updateTime: Date.now(),
              } as DeviceStateChangedData);
            }
          } else {
            // 新设备：创建完整条目
            const bag = new PropertyBag();
            const tslDef = registry.getModel(deviceType);
            bag.init(tslDef.properties, shadow.state);

            this.devices.set(deviceId, {
              info: {
                deviceId: deviceId,
                deviceType: deviceType,
                online: shadow.online,
                lastUpdateTime: Date.now(),
                state: shadow.state,
              },
              propertyBag: bag,
              displayName: this.getDisplayInfo(deviceId, 'displayName', deviceId),
              room: this.getDisplayInfo(deviceId, 'room', '默认房间'),
            });
          }
          DeviceRepository.getInstance().updateDeviceState(deviceId, shadow.state);
          updatedCount++;
        } catch (shadowErr) {
          Logger.warn(TAG, '云端影子获取失败');
        }
      }

      this.synced = true;
      if (updatedCount > 0) {
        this.notifyListChanged();
      }
    } catch (err) {
      Logger.error(TAG, '云端刷新失败');
    } finally {
      this.cloudRefreshPending = false;
    }
  }

  /**
   * 对比影子状态与 PropertyBag 当前值，判断是否有实际变化。
   *
   * 云端影子轮询会周期性拉取全量属性，多数情况下只有部分属性变化
   * （如温度/湿度）。若无任何变化，就不需要触发 UI 重建，避免打断
   * 用户正在编辑的输入框（组件重建 → TextInput 失焦 → 键盘收缩）。
   *
   * 仅比较 TSL 中定义的属性（batchUpdate 也只处理这些字段），
   * 影子中的未知字段不参与比较。
   *
   * 类型归一化：网关/固件端上报的 bool 属性可能是整数 0/1，而 PropertyBag
   * 中已通过 normalizeValue 转成 boolean。若直接用 !== 比较，`true !== 1` 会让
   * 每次轮询都误判为"有变化"，触发无谓的组件树重建（按钮闪跳）。
   */
  private hasStateChanged(bag: PropertyBag, incoming: Record<string, ESObject>): boolean {
    const keys: string[] = Object.keys(incoming);
    for (let i: number = 0; i < keys.length; i++) {
      const key: string = keys[i];
      if (!bag.hasKey(key)) {
        continue;
      }
      const def: PropertyDef | undefined = bag.getDef(key);
      const cur: ESObject = bag.get<ESObject>(key);
      let incomingVal: ESObject = incoming[key];
      if (def && def.type === PropertyType.BOOL && typeof incomingVal === 'number') {
        incomingVal = incomingVal !== 0;
      }
      if (cur !== incomingVal) {
        return true;
      }
    }
    return false;
  }

  private startCloudPolling(): void {
    this.stopCloudPolling();
    Logger.info(TAG, `启动云端影子轮询 (${this.CLOUD_POLL_INTERVAL_MS}ms)`);
    this.cloudPollTimer = setInterval(() => {
      this.refreshAllDevices();
    }, this.CLOUD_POLL_INTERVAL_MS);
  }

  private stopCloudPolling(): void {
    if (this.cloudPollTimer !== null) {
      clearInterval(this.cloudPollTimer);
      this.cloudPollTimer = null;
      Logger.info(TAG, '云端影子轮询已停止');
    }
  }

  getNetworkMode(): NetworkMode {
    return this.networkMode;
  }

  /**
   * 将所有设备标记为离线并通知 UI 刷新
   *
   * 在过渡阶段（PROBING_CLOUD/OFFLINE）调用，防止用户在连接不稳定时
   * 对已断开的设备发起必失败的操作。
   * 后续 WSS 重连或云端轮询恢复后会更新为真实的在线状态。
   */
  private markAllDevicesOffline(): void {
    let changed = false;
    this.devices.forEach((data: DeviceViewData) => {
      if (data.info.online) {
        data.info.online = false;
        changed = true;
      }
    });
    if (changed) {
      Logger.info(TAG, `已将所有设备标记为离线 (模式: ${this.networkMode})`);
      this.notifyListChanged();
    }
  }

  // ============================================================
  // 设备信息编辑
  // ============================================================

  /**
   * 通知 UI 层：设备列表数据已变更，需要刷新统计与列表。
   *
   * 在 ViewModel 完成所有内部状态更新后调用，消除 Index 与 ViewModel
   * 双重订阅同一 WSS 事件时的回调时序竞态问题。
   *
   * 所有修改设备列表或设备 online/state 数据的 public/event-handler 方法
   * 必须在返回前调用此方法。
   */
  private notifyListChanged(): void {
    EventHub.getInstance().emit(DeviceEvents.DEVICE_LIST_CHANGED, {});
  }

  // ============================================================
  // 设备信息编辑
  // ============================================================

  /**
   * 更新设备信息（displayName / room）
   *
   * 同时更新 DeviceRepository（持久化）和内存中的 DeviceViewData。
   *
   * @param deviceId    设备 ID
   * @param displayName 新的显示名称（可选）
   * @param room        新的房间名（可选）
   */
  async updateDeviceInfo(deviceId: string, displayName?: string, room?: string): Promise<void> {
    const repo = DeviceRepository.getInstance();
    const deviceData = this.devices.get(deviceId);

    if (!deviceData) {
      Logger.warn(TAG, '更新设备信息失败，未找到设备');
      return;
    }

    // 先同步更新内存，确保 UI 立即刷新（避免异步持久化期间读到旧值）
    if (displayName !== undefined) {
      deviceData.displayName = displayName;
    }
    if (room !== undefined) {
      deviceData.room = room;
    }

    // 通知 UI 层设备信息已更新（必须在 await 之前发送，确保回调中读到最新内存值）
    EventHub.getInstance().emit(DeviceEvents.UPDATED, {
      deviceId: deviceId,
      displayName: displayName,
      room: room,
    } as DeviceUpdatedData);

    // 异步持久化到本地存储（不阻塞 UI）
    if (displayName !== undefined) {
      await repo.updateDisplayName(deviceId, displayName);
    }
    if (room !== undefined) {
      await repo.updateRoom(deviceId, room);
    }

    Logger.info(TAG, '设备信息已更新');
    this.notifyListChanged();
  }

  /**
   * 处理 UPDATED 事件（设备信息更新后刷新内存中的 DeviceViewData）
   */
  private handleDeviceUpdated(data: DeviceUpdatedData): void {
    const deviceData = this.devices.get(data.deviceId);
    if (!deviceData) {
      return;
    }

    if (data.displayName !== undefined) {
      deviceData.displayName = data.displayName;
    }
    if (data.room !== undefined) {
      deviceData.room = data.room;
    }
    this.notifyListChanged();
  }

  /**
   * 获取设备显示信息（displayName / room）
   *
   * 优先从 DeviceRepository 持久化数据读取，回退到默认值。
   *
   * @param deviceId   设备 ID
   * @param field      字段名
   * @param defaultVal 默认值
   */
  private getDisplayInfo(deviceId: string, field: string, defaultVal: string): string {
    const repo = DeviceRepository.getInstance();
    const entry = repo.get(deviceId);
    if (!entry) {
      return defaultVal;
    }
    if (field === 'displayName') {
      return entry.displayName || defaultVal;
    }
    if (field === 'room') {
      return entry.room || defaultVal;
    }
    return defaultVal;
  }
}
