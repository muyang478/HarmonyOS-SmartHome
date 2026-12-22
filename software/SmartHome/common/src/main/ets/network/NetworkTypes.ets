// ============================================================
// common/network/NetworkTypes.ets
// 网络层类型定义
//

//
// 包含网关统一响应格式、设备信息、WSS 推送事件等核心类型。
// 所有接口字段采用 camelCase 命名（App↔网关层协议约定）。
// ============================================================

// ---- 网关统一响应 ----

/**
 * 网关统一响应格式
 *
 * 网关所有 HTTPS 响应均使用此结构。

 */
export interface ApiResponse<T = ESObject> {
  /** 业务状态码: 200 成功, 201 注册成功, 4xx 客户端错误, 5xx 网关/设备错误 */
  code: number;
  /** 提示信息，可直接用于 Toast 展示 */
  message: string;
  /** 网关生成此响应的 13 位毫秒级时间戳 */
  timestamp: number;
  /** 核心业务数据载体，类型可为 Object 或 Array */
  data: T;
}

// ---- 设备列表 ----

/**
 * 设备列表响应 (GET /api/v1/devices)
 */
export interface DeviceListResponse {
  /** 设备总数 */
  total: number;
  /** 设备数组 */
  list: DeviceInfo[];
}

/**
 * 设备基础信息
 *
 * 来自 GET /api/v1/devices 列表项 或 WSS INITIAL_SYNC
 */
export interface DeviceInfo {
  /** 设备唯一标识，如 "light_01" */
  deviceId: string;
  /** 设备类型枚举: light | door | air_conditioner | temp_humidity */
  deviceType: string;
  /** 是否在线（由 MQTT /status 推导） */
  online: boolean;
  /** 最后一次状态更新的 13 位毫秒时间戳 */
  lastUpdateTime: number;
  /** 设备状态对象（camelCase），结构随 deviceType 变化 */
  state: Record<string, ESObject>;
}

// ---- 设备控制指令 ----

/**
 * 设备控制指令请求体 (POST /api/v1/devices/{deviceId}/action)
 *

 */
export interface DeviceActionRequest {
  /** 动作名，如 "set_power"、"set_ac" */
  action: string;
  /** 参数对象（camelCase），如 { powerState: 1 } */
  params: Record<string, ESObject>;
}

/**
 * 设备控制指令响应
 */
export interface DeviceActionResponse {
  /** 设备 ID */
  deviceId: string;
  /** 指令执行后设备的最新状态（camelCase） */
  state: Record<string, ESObject>;
}

// ---- 设备注册 ----

/**
 * 设备注册请求体 (POST /api/v1/devices/register)
 *

 */
export interface DeviceRegisterRequest {
  /** 设备注册 ID（APP 根据广播名生成，如 light_a2b） */
  deviceId: string;
  /** 设备类型枚举 */
  deviceType: string;
  /** ESP32 MAC 地址 */
  macAddress: string;
  /** ESP32 局域网 IP（由 BLE Notify 返回） */
  localIp: string;
  /** Base64 编码的 AES-256 密钥（由 APP HUKS 生成，仅传输一次） */
  aesKey: string;
  /** 房间名称 */
  room?: string;
  /** 固件版本 */
  version?: string;
}

/**
 * 设备注册响应
 */
export interface DeviceRegisterResponse {
  /** 设备 ID */
  deviceId: string;
  /** 注册时间（ISO 8601 格式） */
  registeredAt: string;
}

// ---- WSS 实时推送 ----

/**
 * WSS 推送事件信封
 *

 */
export interface WSSEvent {
  /** 事件类型: DEVICE_STATE_CHANGED | DEVICE_STATUS_CHANGED | INITIAL_SYNC | DEVICE_REGISTERED */
  eventType: string;
  /** 事件负载 */
  data: WSSEventData;
}

/**
 * WSS 事件负载数据
 *
 * 不同 eventType 携带不同字段子集：
 *   - INITIAL_SYNC:      仅 devices
 *   - DEVICE_STATE_CHANGED: deviceId + state + updateTime
 *   - DEVICE_STATUS_CHANGED: deviceId + online + reason + updateTime
 */
export interface WSSEventData {
  /** 设备 ID */
  deviceId?: string;
  /** 设备状态对象（camelCase） */
  state?: Record<string, ESObject>;
  /** 更新时间戳 */
  updateTime?: number;
  /** 是否在线 */
  online?: boolean;
  /** 离线原因，如 "offline_lwt" */
  reason?: string;
  /** 全量设备列表（仅 INITIAL_SYNC 事件） */
  devices?: DeviceInfo[];
}

// ---- 请求上下文 ----

/**
 * 请求上下文（供拦截器链传递）
 */
export interface RequestContext {
  /** HTTP 方法: GET / POST */
  method: string;
  /** 请求路径，如 "/api/v1/devices" */
  path: string;
  /** 请求体 */
  body?: ESObject;
  /** 附加请求头 */
  headers?: Record<string, string>;
}

// ---- 云端模式 Token ----

/**
 * IAM Token 响应 (GET {cloudBackendUrl}/api/v1/cloud/auth)
 *

 * 由 common/network/CloudApiService.fetchToken() 消费
 */
export interface IAMTokenResponse {
  /** IAM Token，APP 需在 HTTPS Header X-Auth-Token 中携带 */
  accessToken: string;
  /** Token 有效期（秒），固定 86400（24h） */
  expiresIn: number;
  /** IoTDA 项目 ID，用于拼接 IoTDA REST API 路径 */
  projectId: string;
  /** IoTDA REST API 端点地址（HTTPS URL） */
  endpoint: string;
}

// ---- 网络模式 ----

/**
 * 网络模式枚举（LAN / Cloud 双模架构）
 */
export enum NetworkMode {
  /** LAN 可达，直连 Bridge Server HTTP/WSS — 首选模式，最低延迟 */
  LAN_PREFERRED = 'LAN_PREFERRED',
  /** LAN 连续 3 次失败，正在探测云端 */
  PROBING_CLOUD = 'PROBING_CLOUD',
  /** 云端可达，所有调用走 IoTDA REST API */
  CLOUD_ACTIVE  = 'CLOUD_ACTIVE',
  /** LAN 和云端均不可达 */
  OFFLINE       = 'OFFLINE',
}

// ---- IoTDA 云端类型 ----

/**
 * IoTDA 设备列表项 (GET /v5/iot/{projectId}/devices)
 */
export interface IoTDADeviceItem {
  device_id: string;
  node_id: string;
  product_id: string;
  gateway_id: string;
  device_name: string;
  status: string;  // 'ONLINE' | 'OFFLINE' | 'INACTIVE'
  description: string;
}

/**
 * IoTDA 设备列表响应
 */
export interface IoTDADeviceListResponse {
  devices: IoTDADeviceItem[];
  page: IoTDAPageInfo;
}

/** IoTDA 分页信息 */
export interface IoTDAPageInfo {
  count: number;
  marker: string;
}

/**
 * IoTDA 设备影子响应 (GET /v5/iot/{projectId}/devices/{deviceId}/shadow)
 */
export interface IoTDAShadowResponse {
  device_id: string;
  shadow: IoTDAShadowItem[];
}

/** IoTDA 影子单条记录 */
export interface IoTDAShadowItem {
  reported: IoTDAShadowReported;
}

/** IoTDA 影子上报数据 */
export interface IoTDAShadowReported {
  properties: Record<string, ESObject>;
}

/**
 * IoTDA 命令下发响应 (POST .../devices/{deviceId}/commands)
 */
export interface IoTDACommandResponse {
  command_id: string;
  result: Record<string, ESObject>;
}

/**
 * 云端设备状态（CloudApiService 从 IoTDA 影子解析后返回）
 *
 * state 为 camelCase 扁平对象，与 LAN DeviceInfo.state 结构一致，
 * 可直接传入 PropertyBag.batchUpdate()。
 */
export interface CloudDeviceState {
  deviceId: string;
  state: Record<string, ESObject>;
  online: boolean;
}
