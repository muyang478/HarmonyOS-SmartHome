// ============================================================
// common/repository/RepositoryTypes.ets
// 数据仓库层类型定义
//

//
// 定义仓库层的核心数据结构:
//   - 持久化存储键常量
//   - 用户偏好数据类型
//   - 仓库操作结果
// ============================================================

/**
 * 持久化存储键常量
 *
 * 所有 AppStorage / Preferences 键名集中管理，避免魔法字符串。
 */
export class StorageKeys {
  /** 网关 HTTPS 基地址 */
  static readonly GATEWAY_BASE_URL = 'gatewayBaseUrl';
  /** 网关 WSS 地址 */
  static readonly GATEWAY_WSS_URL = 'gatewayWSSUrl';
  /** 网关 IP 地址 */
  static readonly GATEWAY_HOST = 'gatewayHost';
  /** 网关配置是否已完成 */
  static readonly GATEWAY_CONFIGURED = 'gatewayConfigured';
  /** WSS 连接状态 */
  static readonly CONNECTION_STATUS = 'connectionStatus';
  /** 安全日志开关 */
  static readonly SECURITY_LOG_ENABLED = 'securityLogEnabled';
  /** 用户房间配置 */
  static readonly ROOM_CONFIG = 'roomConfig';
  /** 设备名称自定义映射 */
  static readonly DEVICE_NAMES = 'deviceNames';
  /** 上次使用的 WiFi SSID */
  static readonly LAST_WIFI_SSID = 'lastWifiSSID';
}

/**
 * 用户偏好数据
 */
export interface UserPreferences {
  /** 网关 HTTPS 基地址 */
  gatewayBaseUrl: string;
  /** 网关 WSS 地址 */
  gatewayWSSUrl: string;
  /** 网关 IP */
  gatewayHost: string;
  /** 是否已配置网关 */
  gatewayConfigured: boolean;
  /** 房间列表 */
  rooms: string[];
  /** 安全日志是否启用 */
  securityLogEnabled: boolean;
}

/**
 * 仓库操作结果
 */
export interface StoreResult {
  /** 操作是否成功 */
  success: boolean;
  /** 数据 */
  data?: Object;
  /** 错误信息 */
  error?: string;
}

/**
 * 设备缓存数据（本地持久化的设备信息摘要）
 */
export interface DeviceCacheEntry {
  /** 设备 ID */
  deviceId: string;
  /** 设备类型 */
  deviceType: string;
  /** 设备名称（用户自定义） */
  displayName: string;
  /** 房间名 */
  room: string;
  /** 是否置顶/收藏 */
  favorite: boolean;
  /** 上次在线时间 */
  lastSeenAt: number;
  /** 设备状态快照 (来自网关 WSS INITIAL_SYNC / STATE_CHANGED) */
  state?: Record<string, ESObject>;
}

/**
 * 设备缓存映射: deviceId → DeviceCacheEntry
 */
export type DeviceCacheMap = Record<string, DeviceCacheEntry>;
