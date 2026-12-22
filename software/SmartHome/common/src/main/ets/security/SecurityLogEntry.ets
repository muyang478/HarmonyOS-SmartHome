// ============================================================
// common/security/SecurityLogEntry.ets
// 安全日志条目模型与事件类型常量（可选模块）
//

//
// 核心职责:
//   1. 定义安全日志级别枚举 (LogLevel)
//   2. 定义安全日志条目接口 (SecurityLogEntry)
//   3. 定义安全事件类型常量 (SecurityEventType)
//
// 可选模块: 仅当 SecurityEventBus 初始化时使用。
//   不初始化则所有 publish() 调用静默返回，零开销。
// ============================================================

/**
 * 安全日志级别
 */
export enum SecurityLogLevel {
  DEBUG = 'debug',
  INFO  = 'info',
  WARN  = 'warn',
  ERROR = 'error',
}

/**
 * 安全日志条目
 */
export interface SecurityLogEntry {
  /** 事件类型标识 */
  type: string;
  /** 日志级别 */
  level: SecurityLogLevel;
  /** 人类可读描述 */
  message: string;
  /** 详细数据（可折叠查看） */
  detail?: Record<string, Object>;
  /** 13 位毫秒时间戳 */
  timestamp: number;
}

/**
 * 预定义安全事件类型常量
 */
export class SecurityEventType {
  // TLS 相关
  static readonly CERT_LOADED: string = 'CERT_LOADED';
  static readonly TLS_HANDSHAKE: string = 'TLS_HANDSHAKE';
  static readonly TLS_ERROR: string = 'TLS_ERROR';

  // HTTPS 相关
  static readonly HTTPS_REQUEST: string = 'HTTPS_REQUEST';
  static readonly HTTPS_RESPONSE: string = 'HTTPS_RESPONSE';

  // WSS 相关
  static readonly WSS_CONNECTED: string = 'WSS_CONNECTED';
  static readonly WSS_CONNECT_FAILED: string = 'WSS_CONNECT_FAILED';
  static readonly WSS_DISCONNECTED: string = 'WSS_DISCONNECTED';
  static readonly WSS_STATE_SYNC: string = 'WSS_STATE_SYNC';

  // 设备相关
  static readonly DEVICE_ONLINE_CHANGE: string = 'DEVICE_ONLINE_CHANGE';
  static readonly DEVICE_CMD_SENT: string = 'DEVICE_CMD_SENT';
  static readonly DEVICE_CMD_RESULT: string = 'DEVICE_CMD_RESULT';

  // 加密相关
  static readonly CMD_ENCRYPTED: string = 'CMD_ENCRYPTED';
  static readonly CMD_DECRYPTED: string = 'CMD_DECRYPTED';

  // BLE 配网相关
  static readonly BLE_SCAN_START: string = 'BLE_SCAN_START';
  static readonly BLE_DEVICE_FOUND: string = 'BLE_DEVICE_FOUND';
  static readonly BLE_CONNECTED: string = 'BLE_CONNECTED';
  static readonly BLE_KEY_DELIVERED: string = 'BLE_KEY_DELIVERED';
  static readonly BLE_PROVISION_DONE: string = 'BLE_PROVISION_DONE';

  // HUKS 密钥生命周期
  static readonly HUKS_KEY_GEN_START: string = 'HUKS_KEY_GEN_START';
  static readonly HUKS_KEY_GEN_DONE: string = 'HUKS_KEY_GEN_DONE';
  static readonly HUKS_KEY_GEN_FAILED: string = 'HUKS_KEY_GEN_FAILED';
  static readonly HUKS_KEY_IMPORTED: string = 'HUKS_KEY_IMPORTED';
  static readonly HUKS_KEY_DELETED: string = 'HUKS_KEY_DELETED';
  static readonly HUKS_KEY_REGISTERED: string = 'HUKS_KEY_REGISTERED';
}
