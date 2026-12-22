// ============================================================
// entry/viewmodel/BLEViewModel.ets
// BLE 配网视图模型 —— DeviceScanPage + ProvisionDialog 与 BLEProvisioner 的桥梁
//

//
// 核心职责:
//   1. 持有 BLEProvisioner 实例与配网状态
//   2. 管理设备增量扫描（实时回调）与用户选中设备
//   3. 管理 WiFi 凭据输入与校验（委托 ProvisionHelper）
//   4. 管理 HUKS 密钥生成（委托 HuksKeyManager）
//   5. 持久化/恢复上次使用的 WiFi SSID（委托 UserPreferenceStore）
//   6. 提供 confirmProvision / retry / cancel / reset 方法供 UI 调用
//
// 使用方式:
//   const vm = BLEViewModel.getInstance();
//   await vm.startDeviceScan((device) => { ... });  // 增量扫描
//   vm.selectDevice(device);                         // 用户选择设备
//   vm.wifiSSID = 'MyWiFi';
//   vm.wifiPassword = 'password';
//   await vm.confirmProvision();                     // 开始配网
// ============================================================

import {
  BLEProvisioner,
  ProvisionState,
  BLEScanner,
  isBluetoothEnabled,
  ScanResult,
  WiFiCredential,
  HuksKeyManager,
  GeneratedKey,
  UserPreferenceStore,
  Logger,
  ProvisionHelper,
  CredentialValidation,
  StorageKeys,
  EventHub,
  DeviceEvents,
} from 'common';
import wifiManager from '@ohos.wifiManager';

const TAG = 'BLEViewModel';

/**
 * BLE 配网视图模型（单例）
 *
 * 管理配网全流程的状态，连接 DeviceScanPage / ProvisionDialog UI 与 BLEProvisioner 业务逻辑。
 */
@Observed
export class BLEViewModel {
  static instance: BLEViewModel | null = null;

  // ---- 配网状态机 ----
  provisioner: BLEProvisioner = new BLEProvisioner();

  // ---- 设备扫描 ----
  /** 扫描到的设备列表 */
  scannedDevices: ScanResult[] = [];
  /** 是否正在扫描 */
  isScanning: boolean = false;
  /** 扫描错误信息 */
  scanError: string = '';
  /** 用户选中的设备 */
  selectedDevice: ScanResult | null = null;

  // ---- WiFi 输入字段 ----
  wifiSSID: string = '';
  wifiPassword: string = '';

  // ---- HUKS 密钥（配网流程中生成，完成后可清理） ----
  aesKeyBase64: string = '';
  keyAlias: string = '';

  // ---- 弹窗控制 ----
  showDialog: boolean = false;

  // ---- 发现设备（配网成功后的设备信息） ----
  discoveredDeviceName: string = '';
  discoveredDeviceIP: string = '';

  static getInstance(): BLEViewModel {
    if (!BLEViewModel.instance) {
      BLEViewModel.instance = new BLEViewModel();
    }
    return BLEViewModel.instance;
  }

  // ============================================================
  // 凭证校验
  // ============================================================

  validateCredential(): CredentialValidation {
    return ProvisionHelper.validateWiFiCredential(this.wifiSSID, this.wifiPassword);
  }

  isCredentialValid(): boolean {
    return this.validateCredential().valid;
  }

  // ============================================================
  // 设备扫描（增量模式）
  // ============================================================

  /**
   * 启动增量设备扫描（DeviceScanPage 打开时调用）
   *
   * 通过 onDeviceFound 回调实时通知新发现的设备。
   * 扫描持续 30 秒后自动结束。
   *
   * @param onDeviceFound 发现新设备时的回调
   */
  async startDeviceScan(onDeviceFound?: (device: ScanResult) => void): Promise<void> {
    this.isScanning = true;
    this.scanError = '';
    this.scannedDevices = [];
    this.provisioner.reset();
    this.selectedDevice = null;

    try {
      const scanner: BLEScanner = BLEScanner.getInstance();

      const onDeviceFoundWrapper: (device: ScanResult) => void = (device: ScanResult) => {
        this.scannedDevices.push(device);
        if (onDeviceFound) {
          onDeviceFound(device);
        }
      };

      const allDevices: ScanResult[] = await scanner.scanForDevices(onDeviceFoundWrapper, 30000);
      // 扫描正常结束时，用最终完整列表替换（已在扫描过程中通过 onDeviceFound 增量添加）
      this.scannedDevices = allDevices;
      Logger.info(TAG, `设备扫描完成: 发现 ${this.scannedDevices.length} 台设备`);
    } catch (err) {
      this.scanError = String(err);
      Logger.error(TAG, '设备扫描失败');
    } finally {
      this.isScanning = false;
    }
  }

  /**
   * 停止设备扫描
   *
   * 主动停止 BLE 扫描，在页面销毁或用户离开时调用。
   */
  stopDeviceScan(): void {
    const scanner: BLEScanner = BLEScanner.getInstance();
    scanner.stopScanning();
    this.isScanning = false;
  }

  /**
   * 用户从列表中选择一台设备
   */
  selectDevice(device: ScanResult): void {
    this.selectedDevice = device;
    Logger.info(TAG, '用户选中设备');
  }

  /**
   * 重新扫描设备
   */
  async rescanDevices(): Promise<void> {
    const onFound: ((device: ScanResult) => void) | undefined = undefined;
    await this.startDeviceScan(onFound);
  }

  // ============================================================
  // WiFi SSID 持久化
  // ============================================================

  /**
   * 获取系统当前连接的 WiFi SSID
   *
   * 通过 @ohos.wifiManager 获取当前 WiFi 信息，自动填充至 SSID 输入框。
   * 若获取失败（如未连接 WiFi 或权限不足），静默降级，不影响手动输入。
   */
  async getCurrentWiFiSSID(): Promise<string> {
    try {
      const linkedInfo = await wifiManager.getLinkedInfo();
      const ssid = linkedInfo?.ssid ?? '';
      if (ssid) {
        // HarmonyOS 返回的 SSID 可能带引号，去除之
        return ssid.replace(/^"|"$/g, '');
      }
      return '';
    } catch (err) {
      Logger.warn(TAG, '获取系统 WiFi SSID 失败');
      return '';
    }
  }

  async loadSavedWiFiSSID(): Promise<void> {
    try {
      const store: UserPreferenceStore = UserPreferenceStore.getInstance();
      const saved: string = await store.getLastWifiSSID();
      if (saved && !this.wifiSSID) {
        this.wifiSSID = saved;
        Logger.info(TAG, '已恢复上次 WiFi SSID');
      }
    } catch (err) {
      Logger.warn(TAG, '加载 WiFi SSID 失败');
    }
  }

  private async saveWifiSSID(): Promise<void> {
    if (this.wifiSSID) {
      try {
        const store: UserPreferenceStore = UserPreferenceStore.getInstance();
        await store.saveLastWifiSSID(this.wifiSSID);
      } catch (err) {
        Logger.warn(TAG, '保存 WiFi SSID 失败');
      }
    }
  }

  // ============================================================
  // 配网流程
  // ============================================================

  async startProvisioning(): Promise<void> {
    this.showDialog = true;
    this.scannedDevices = [];
    this.scanError = '';
    this.discoveredDeviceName = '';
    this.discoveredDeviceIP = '';

    // 自动获取系统当前 WiFi SSID（优先）→ 回退到上次保存的值
    if (!this.wifiSSID) {
      const systemSSID = await this.getCurrentWiFiSSID();
      if (systemSSID) {
        this.wifiSSID = systemSSID;
        Logger.info(TAG, '已自动获取系统 WiFi SSID');
      }
    }
    if (!this.wifiSSID) {
      await this.loadSavedWiFiSSID();
    }

    if (!this.aesKeyBase64) {
      try {
        const keyManager: HuksKeyManager = HuksKeyManager.getInstance();
        const deviceIdHint: string = this.selectedDevice
          ? BLEProvisioner.generateDeviceId(this.selectedDevice.deviceName)
          : `iot_new_${Date.now()}`;
        const result: GeneratedKey = await keyManager.generateAndExportKey(deviceIdHint);
        this.aesKeyBase64 = result.keyBase64;
        this.keyAlias = result.keyAlias;
        Logger.info(TAG, 'HUKS 密钥已生成');
      } catch (err) {
        Logger.error(TAG, 'HUKS 密钥生成失败');
      }
    }
  }

  async confirmProvision(): Promise<void> {
    if (!this.isCredentialValid()) {
      Logger.warn(TAG, 'WiFi 凭据校验未通过，拒绝启动配网');
      return;
    }

    if (!this.selectedDevice) {
      Logger.warn(TAG, '未选择设备，拒绝启动配网');
      return;
    }

    Logger.info(TAG, '开始配网');

    if (!this.aesKeyBase64) {
      try {
        const keyManager: HuksKeyManager = HuksKeyManager.getInstance();
        const deviceIdHint: string = BLEProvisioner.generateDeviceId(this.selectedDevice.deviceName);
        const result: GeneratedKey = await keyManager.generateAndExportKey(deviceIdHint);
        this.aesKeyBase64 = result.keyBase64;
        this.keyAlias = result.keyAlias;
      } catch (err) {
        Logger.error(TAG, 'HUKS 密钥生成失败');
        return;
      }
    }

    // 从持久化存储读取网关 IP（由 EntryAbility / SettingsPage 在网关发现/配置后写入）
    const gatewayIp: string = await this.loadGatewayIp();
    if (!gatewayIp) {
      Logger.warn(TAG, '未找到已配置的网关 IP，配网将使用空值（ESP32 端将拒绝）');
    }

    await this.provisioner.provisionDevice(
      this.selectedDevice,
      this.wifiSSID,
      this.wifiPassword,
      this.aesKeyBase64,
      gatewayIp
    );

    // provisionDevice 内部已包含网关注册（POST /api/v1/devices/register），
    // finished后 state 为 COMPLETED。从 provisionResult 中读取设备 IP。
    if (this.provisioner.provisionResult) {
      this.discoveredDeviceIP = this.provisioner.provisionResult.ip ?? '';
    }
    this.discoveredDeviceName = this.selectedDevice.deviceName;

    if (this.provisioner.state === ProvisionState.COMPLETED) {
      await this.saveWifiSSID();
      // 通知设备列表刷新（本地缓存已通过 BLEProvisioner 内部的 ensureEntry 持久化）
      EventHub.getInstance().emit(DeviceEvents.REGISTERED, {
        deviceId: this.provisioner.deviceId,
      });
    }
  }

  // ============================================================
  // 网关 IP 获取
  // ============================================================

  /**
   * 从持久化存储中加载网关 IP
   *
   * 优先读取 UserPreferenceStore 中由 EntryAbility / SettingsPage 在网关发现
   * 或手动配置后保存的 gatewayHost 值。若未找到则返回空字符串。
   *
   * @returns 网关 IP 字符串，未配置时返回 ''
   */
  private async loadGatewayIp(): Promise<string> {
    try {
      const store: UserPreferenceStore = UserPreferenceStore.getInstance();
      const host: string = await store.getString(StorageKeys.GATEWAY_HOST, '');
      if (host) {
        Logger.info(TAG, '已加载网关 IP');
        return host;
      }
    } catch (err) {
      Logger.warn(TAG, '加载网关 IP 失败');
    }
    return '';
  }

  // ============================================================
  // 配网流程控制
  // ============================================================

  async retryProvision(): Promise<void> {
    const ssid: string = this.wifiSSID;
    const pwd: string = this.wifiPassword;
    const aesKey: string = this.aesKeyBase64;
    const gatewayIp: string = await this.loadGatewayIp();

    if (this.selectedDevice) {
      await this.provisioner.provisionDevice(this.selectedDevice, ssid, pwd, aesKey, gatewayIp);
    } else {
      this.provisioner.retry(ssid, pwd, aesKey, gatewayIp);
    }

    if (this.provisioner.provisionResult) {
      this.discoveredDeviceIP = this.provisioner.provisionResult.ip ?? '';
    }
    if (this.provisioner.discoveredDevice) {
      this.discoveredDeviceName = this.provisioner.discoveredDevice.deviceName;
    }
  }

  async cancelProvision(): Promise<void> {
    this.provisioner.reset();
    this.showDialog = false;
    this.scannedDevices = [];
    this.isScanning = false;
    this.selectedDevice = null;
    this.discoveredDeviceName = '';
    this.discoveredDeviceIP = '';
  }

  closeProvisionDialog(): void {
    this.provisioner.reset();
    this.showDialog = false;
    this.discoveredDeviceName = '';
    this.discoveredDeviceIP = '';
    this.scannedDevices = [];
    this.isScanning = false;
    this.selectedDevice = null;
  }

  resetAll(): void {
    this.provisioner.reset();
    this.showDialog = false;
    this.scannedDevices = [];
    this.isScanning = false;
    this.scanError = '';
    this.selectedDevice = null;
    this.wifiSSID = '';
    this.wifiPassword = '';
    this.aesKeyBase64 = '';
    this.keyAlias = '';
    this.discoveredDeviceName = '';
    this.discoveredDeviceIP = '';
  }
}
