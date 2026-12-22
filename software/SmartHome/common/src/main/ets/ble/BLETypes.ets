// ============================================================
// common/ble/BLETypes.ets
// BLE 配网模块类型定义
//

// ============================================================

/**
 * BLE 扫描结果
 */
export interface ScanResult {
  /** 系统分配的 BLE 设备 ID (用于 connect) */
  deviceId: string;
  /** 广播名，如 "SmartHome_Light_0A2B" */
  deviceName: string;
  /** 信号强度 (dBm) */
  rssi: number;
  /** MAC 地址后缀 (从广播名解析) */
  macAddress: string;
}

/**
 * 配网下发数据 — 写入 0xFF02 特征值
 *
 * 打包 ssid, pwd, aes_key (来自 HuksKeyManager), gateway_ip (来自 GatewayDiscoverer)
 */
export interface ProvisionData {
  /** WiFi SSID */
  ssid: string;
  /** WiFi 密码 */
  pwd: string;
  /** 配网兼容字段，不提供防重放保证 */
  token: string;
  /** Base64 编码的 AES-256 密钥 (来自 HuksKeyManager.generateAndExportKey) */
  aes_key: string;
  /** 网关局域网 IP (来自 GatewayDiscoverer.startDiscovery) */
  gateway_ip: string;
  /** 设备 ID (由 APP 根据广播名生成，下发至 ESP32 确保与网关注册一致) */
  device_id: string;
}

/**
 * 配网结果 — 来自 0xFF03 Notify 回执
 */
export interface ProvisionResult {
  /** 状态码，200 = 成功 */
  code: number;
  /** 状态描述 */
  msg: string;
  /** 设备获取到的局域网 IP (成功时) */
  ip?: string;
}

/**
 * 用户输入的 WiFi 凭证
 */
export interface WiFiCredential {
  ssid: string;
  password: string;
}
