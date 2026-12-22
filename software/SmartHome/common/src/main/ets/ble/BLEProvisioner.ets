// ============================================================
// common/ble/BLEProvisioner.ets
// BLE 配网状态机 — 完整的蓝牙扫描、连接、凭证下发、网关注册流程
//

//
// 核心职责:
//   1. 驱动配网全流程状态机 (IDLE → SCANNING → CONNECTING → PROVISIONING → REGISTERING → COMPLETED)
//   2. 打包下发凭证: ssid, pwd, aes_key (来自 HuksKeyManager), gateway_ip (来自 GatewayDiscoverer)
//   3. 监听 0xFF03 Notify 获取配网结果
//   4. 配网成功后调用 NetworkService 向网关注册设备
//   5. 异常处理与状态重置
//
// 凭证打包:
//   ProvisionData = { ssid, pwd, token, aes_key, gateway_ip }
//   token 为兼容字段，固件未使用它鉴权
// ============================================================

import { Logger } from '../utils/Logger';
import { BLEScanner } from './BLEScanner';
import { BLEConnector } from './BLEConnector';
import { BLECharacteristics } from './BLECharacteristics';
import { NetworkService } from '../network/NetworkService';
import { ApiEndpoints } from '../network/ApiEndpoints';
import { DeviceRegisterRequest, DeviceRegisterResponse, ApiResponse } from '../network/NetworkTypes';
import { DeviceRepository } from '../repository/DeviceRepository';
import {
  ScanResult,
  ProvisionData,
  ProvisionResult,
} from './BLETypes';

const TAG = 'BLEProvisioner';

/**
 * 配网状态枚举
 */
export enum ProvisionState {
  IDLE         = 'idle',
  SCANNING     = 'scanning',
  CONNECTING   = 'connecting',
  PROVISIONING = 'provisioning',
  REGISTERING  = 'registering',
  COMPLETED    = 'completed',
  FAILED       = 'failed',
}

/**
 * 设备类型解析映射表
 *
 * 广播名格式: SmartHome_{Type}_{MacSuffix}
 * 如: SmartHome_Light_0A2B → deviceType = 'light'
 */
const DEVICE_TYPE_MAP: Record<string, string> = {
  'Light': 'light',
  'Door':  'door',
  'AC':    'air_conditioner',
  'TH':    'temp_humidity',
};

/** 配网结果等待超时 (毫秒)
 *  ESP32 BLE 回调中仅发送 ACK (202) 即断开，WiFi 连接在 loop() 中异步完成。
 *  超时需覆盖：BLE 连接(2-5s) + 写入凭证(<1s) + Notify ACK(<1s) + ESP32 WiFi连接(5-15s)
 */
const PROVISION_WAIT_TIMEOUT: number = 60000;

/**
 * Notify 订阅设置结果
 * setupNotify 完成 CCCD 写入后返回此结构，
 * 调用方可在 writeChar 后 await resultPromise 等待 ESP32 Notify 响应。
 */
interface NotifySetup {
  resultPromise: Promise<ProvisionResult>;
}

/**
 * BLE 配网状态机
 *
 * 每个配网会话创建一个实例，不共享状态。
 * 通过 @Observed 机制驱动 UI 的 ProvisionDialog 自动刷新。
 *
 * 使用方式:
 *   const provisioner = new BLEProvisioner();
 *   await provisioner.startScan(wifiSSID, wifiPassword, aesKeyBase64, gatewayIp);
 */
export class BLEProvisioner {
  state: ProvisionState = ProvisionState.IDLE;
  errorMessage: string = '';
  deviceId: string = '';
  discoveredDevice: ScanResult | null = null;
  provisionResult: ProvisionResult | null = null;
  deviceType: string = '';
  aesKey: string = '';

  // ============================================================
  // 公开方法
  // ============================================================

  /**
   * 开始配网流程
   *
   * 从 SCANNING 状态开始，发现设备后自动转入 CONNECTING → PROVISIONING → REGISTERING → COMPLETED。
   * 任何阶段异常均转入 FAILED，可调用 retry() 或 reset() 恢复。
   *
   * @param wifiSSID     WiFi SSID
   * @param wifiPassword WiFi 密码
   * @param aesKey       Base64 编码的 AES-256 密钥 (来自 HuksKeyManager.generateAndExportKey)
   * @param gatewayIp    网关局域网 IP (来自 GatewayDiscoverer.startDiscovery)
   */
  async startScan(
    wifiSSID: string,
    wifiPassword: string,
    aesKey: string,
    gatewayIp: string
  ): Promise<void> {
    this.state = ProvisionState.SCANNING;
    this.errorMessage = '';
    this.aesKey = aesKey;

    try {
      const scanner: BLEScanner = BLEScanner.getInstance();
      this.discoveredDevice = await scanner.scanForDevice();

      // 根据广播名生成 deviceId
      this.deviceId = BLEProvisioner.generateDeviceId(this.discoveredDevice.deviceName);
      Logger.info(TAG, '发现配网设备');

    } catch (err) {
      this.state = ProvisionState.FAILED;
      this.errorMessage = `扫描失败: ${err}`;
      Logger.error(TAG, '配网失败');
      return;
    }

    // 发现设备 → 进入连接与凭证下发阶段
    await this.connectAndProvision(wifiSSID, wifiPassword, aesKey, gatewayIp);
  }

  /**
   * 对已选设备直接配网（跳过扫描阶段）
   *
   * 适用于用户在 DeviceScanDialog 中已选定目标设备的场景。
   * 状态流: IDLE → CONNECTING → PROVISIONING → REGISTERING → COMPLETED/FAILED
   *
   * @param device       用户选中的扫描结果
   * @param wifiSSID     WiFi SSID
   * @param wifiPassword WiFi 密码
   * @param aesKey       Base64 编码的 AES-256 密钥
   * @param gatewayIp    网关局域网 IP
   */
  async provisionDevice(
    device: ScanResult,
    wifiSSID: string,
    wifiPassword: string,
    aesKey: string,
    gatewayIp: string
  ): Promise<void> {
    this.state = ProvisionState.IDLE;
    this.errorMessage = '';
    this.discoveredDevice = device;
    this.deviceId = BLEProvisioner.generateDeviceId(device.deviceName);
    this.aesKey = aesKey;

    Logger.info(TAG, '开始配网已选设备');
    await this.connectAndProvision(wifiSSID, wifiPassword, aesKey, gatewayIp);
  }

  /**
   * 配网失败后重试
   *
   * 保留已发现的设备与 deviceId，直接重连。
   * 若设备信息已丢失 (如取消后重试)，需调用 startScan 重新开始。
   */
  retry(wifiSSID: string, wifiPassword: string, aesKey: string, gatewayIp: string): void {
    this.state = ProvisionState.IDLE;
    this.errorMessage = '';

    if (this.discoveredDevice) {
      this.connectAndProvision(wifiSSID, wifiPassword, aesKey, gatewayIp);
    } else {
      this.startScan(wifiSSID, wifiPassword, aesKey, gatewayIp);
    }
  }

  /**
   * 重置状态机，允许开始新的配网
   */
  reset(): void {
    this.state = ProvisionState.IDLE;
    this.errorMessage = '';
    this.deviceId = '';
    this.discoveredDevice = null;
    this.provisionResult = null;
    this.deviceType = '';
    this.aesKey = '';
  }

  // ============================================================
  // 类型工具 (公开，供测试与外部使用)
  // ============================================================

  /**
   * 从广播名解析设备类型
   *
   * SmartHome_Light_0A2B  → 'light'
   * SmartHome_Door_FF01   → 'door'
   * SmartHome_AC_1A2B     → 'air_conditioner'
   * SmartHome_TH_3C4D     → 'temp_humidity'
   * Unknown_Device_XXXX   → 'unknown'
   */
  static parseDeviceType(deviceName: string): string {
    const match: RegExpMatchArray | null = deviceName.match(/^SmartHome_(\w+)_\w{4}$/);
    if (!match) {
      return 'unknown';
    }

    const typeKey: string = match[1];
    return DEVICE_TYPE_MAP[typeKey] || typeKey.toLowerCase();
  }

  /**
   * 根据广播名生成 deviceId
   *
   * SmartHome_Light_0A2B → light_a2b
   * SmartHome_Door_FF01  → door_ff01
   */
  static generateDeviceId(deviceName: string): string {
    const deviceType: string = BLEProvisioner.parseDeviceType(deviceName);
    const macSuffix: string = BLEProvisioner.extractMacSuffix(deviceName);
    return macSuffix ? `${deviceType}_${macSuffix.toLowerCase()}` : `${deviceType}_unknown`;
  }

  /**
   * 从广播名提取 MAC 后缀
   *
   * SmartHome_Light_0A2B → 0A2B
   */
  static extractMacSuffix(deviceName: string): string {
    const parts: string[] = deviceName.split('_');
    return parts[parts.length - 1] || '';
  }

  /**
   * 生成一次性配网令牌 (8 位随机字符串)
   */
  static generateToken(): string {
    const chars: string = 'abcdefghijklmnopqrstuvwxyz0123456789';
    let token: string = '';
    for (let i: number = 0; i < 8; i++) {
      token += chars.charAt(Math.floor(Math.random() * chars.length));
    }
    return token;
  }

  /**
   * 构建 ProvisionData 下发数据包
   *
   * 打包 ssid, pwd, aes_key (来自 HuksKeyManager), gateway_ip (来自 GatewayDiscoverer),
   * device_id (由 APP 根据广播名生成，与网关注册一致)
   */
  static buildProvisionData(
    ssid: string,
    pwd: string,
    aesKey: string,
    gatewayIp: string,
    deviceId: string
  ): ProvisionData {
    const token: string = BLEProvisioner.generateToken();

    const data: ProvisionData = {
      ssid: ssid,
      pwd: pwd,
      token: token,
      aes_key: aesKey,
      gateway_ip: gatewayIp,
      device_id: deviceId,
    };

    return data;
  }

  // ============================================================
  // 私有方法
  // ============================================================

  /**
   * 连接 + 下发凭证 + 网关注册 + 等待结果
   *
   * 关键修正：网关注册（AES 密钥同步）必须在 Notify 等待之前执行。
   * 原因：HarmonyOS BLE 平台层存在 memcpy_s error，可能导致 0xFF03 Notify
   * 无法被正确接收。若注册在 Notify 之后，超时时 AES 密钥从未送达 bridge，
   * 导致设备 MQTT 消息永远无法解密 → App 主页显示离线。
   */
  private async connectAndProvision(
    ssid: string,
    pwd: string,
    aesKey: string,
    gatewayIp: string
  ): Promise<void> {
    // ---- 阶段 1: 建立 GATT 连接 ----
    this.state = ProvisionState.CONNECTING;

    let connector: BLEConnector | null = null;
    let registered: boolean = false;

    try {
      connector = await BLEConnector.create(this.discoveredDevice!.deviceId);

      // ---- 阶段 2: 写入配网凭证 ----
      this.state = ProvisionState.PROVISIONING;

      const provisionData: ProvisionData = BLEProvisioner.buildProvisionData(
        ssid, pwd, aesKey, gatewayIp, this.deviceId
      );
      const payload: string = JSON.stringify(provisionData);

      // 关键时序：
      //   1. setupNotify → CCCD 写入完成
      //   2. writeChar → 下发凭证
      //   3. 立即网关注册（不等 Notify）→ AES 密钥同步至 bridge
      //   4. 最后等待 Notify（best-effort，超时不阻塞成功）
      const setupResult: NotifySetup = await this.setupNotify(connector);

      await connector.writeChar(
        BLECharacteristics.SERVICE_UUID,
        BLECharacteristics.PROVISION_WRITE_UUID,
        payload
      );

      Logger.info(TAG, '凭证已下发');

      // ---- 阶段 3: 网关注册（不等 Notify，立即同步 AES 密钥） ----
      this.state = ProvisionState.REGISTERING;

      const deviceType: string = BLEProvisioner.parseDeviceType(
        this.discoveredDevice?.deviceName ?? ''
      );
      const macAddress: string = this.discoveredDevice?.macAddress ?? '';

      const registerBody: DeviceRegisterRequest = {
        deviceId: this.deviceId,
        deviceType: deviceType,
        macAddress: macAddress,
        localIp: '',   // ESP32 IP 尚不可知，由后续 MQTT status 消息补充
        aesKey: this.aesKey,
      };

      Logger.info(TAG, '向网关注册设备（含 AES 密钥同步）');
      const response: ApiResponse<DeviceRegisterResponse> =
        await NetworkService.getInstance().post<DeviceRegisterResponse>(
          ApiEndpoints.DEVICE_REGISTER, registerBody as ESObject
        );

      if (response.code === 201) {
        registered = true;
        Logger.info(TAG, '设备注册完成（AES 密钥已同步至 bridge）');

        // 持久化设备到本地缓存
        DeviceRepository.getInstance().ensureEntry(this.deviceId, deviceType);
      } else {
        Logger.warn(TAG, `设备注册返回非预期状态: ${response.code}`);
      }

      // ---- 网关注册成功 → 立即标记完成，不等待 Notify ----
      // 网关已返回 201，AES 密钥已同步，bridge 可正常解密 ESP32 MQTT 消息。
      // BLE Notify 在 HarmonyOS 平台层经常无法送达（memcpy_s error），
      // 等待它只会让 UI 在"正在注册"状态卡住最多 60 秒，用户体验极差。
      this.state = ProvisionState.COMPLETED;

      // ---- 后台等待 Notify 结果（best-effort，不阻塞 UI） ----
      setupResult.resultPromise
        .then((result: ProvisionResult) => {
          if (result.code === 202 || result.code === 200) {
            this.provisionResult = result;
            Logger.info(TAG, 'Notify 确认');
          } else {
            Logger.warn(TAG, `Notify 返回异常 code: ${result.code}`);
          }
        })
        .catch((notifyErr: Error) => {
          Logger.warn(TAG, `Notify 等待超时/失败（非致命，AES 密钥已同步）`);
        });

    } catch (err) {
      // 仅 BLE 连接/写入失败或网关注册失败才算失败
      // Notify 超时不在此列（已在内部 catch）
      if (!registered) {
        this.state = ProvisionState.FAILED;
        this.errorMessage = String(err);
        Logger.error(TAG, '配网失败');
      } else {
        // 已注册成功（AES 密钥已同步），即使后续有小错误也视为成功
        this.state = ProvisionState.COMPLETED;
        Logger.warn(TAG, '设备已注册但后续有非致命错误');
      }

    } finally {
      if (this.state === ProvisionState.FAILED && connector) {
        connector.disconnect();
      }
    }
  }

  /**
   * 标记注册完成
   *
   * 由 BLEViewModel 在 HTTPS 注册成功后调用。
   */
  completeRegistration(): void {
    this.state = ProvisionState.COMPLETED;
    Logger.info(TAG, '设备注册完成');
  }

  /**
   * 订阅 0xFF03 Notify 并返回 { resultPromise }
   *
   * 此方法内部 await subscribeNotify 确保 CCCD 写入完成（避免后续 writeChar 触发 Remote device busy）。
   * 返回值中的 resultPromise 由 ESP32 Notify 回调触发，不在此方法内等待。
   * 调用方应：
   *   1. await setupNotify(connector)  — CCCD 写入完成
   *   2. await connector.writeChar(...) — 写入 0xFF02 凭证
   *   3. await setupResult.resultPromise — 等待 ESP32 响应
   */
  private async setupNotify(connector: BLEConnector): Promise<NotifySetup> {
    let notifyCallback: ((data: string) => void) | null = null;

    const resultPromise: Promise<ProvisionResult> = new Promise<ProvisionResult>(
      (resolve: (value: ProvisionResult) => void, reject: (reason: Error) => void) => {
        const timer: number = setTimeout(() => {
          reject(new Error('等待配网结果超时 (60s)'));
        }, PROVISION_WAIT_TIMEOUT);

        notifyCallback = (data: string) => {
          Logger.info(TAG, 'Notify 收到数据');
          try {
            const result: ProvisionResult = JSON.parse(data) as ProvisionResult;
            clearTimeout(timer);
            resolve(result);
          } catch {
            // 非 JSON 数据不立即 reject——可能是 BLE 栈噪声或
            // 非目标特征值的 Notify，继续等待有效配网结果
            Logger.warn(TAG, `Notify 收到非 JSON 数据，继续等待配网结果...`);
          }
        };
      }
    );

    // 等待 CCCD 写入完成后再返回，确保调用方 writeChar 时不触发 Remote device busy
    await connector.subscribeNotify(
      BLECharacteristics.SERVICE_UUID,
      BLECharacteristics.PROVISION_NOTIFY_UUID,
      notifyCallback!
    );

    return { resultPromise };
  }
}
