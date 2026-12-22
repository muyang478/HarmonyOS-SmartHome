// ============================================================
// common/network/CloudApiService.ets
// 云端 API 服务 — cloud-backend Token 获取 + 华为云 IoTDA REST API
//

//
// 职责:
//   1. 从 cloud-backend 获取 IAM Token（中继地址）
//   2. 封装 IoTDA REST API：设备列表、影子查询、命令下发
//   3. Token 仅内存缓存，不持久化
//
// 与 NetworkService 的区别:
//   - NetworkService 通过 LAN 直连 Bridge Server（单一 baseUrl）
//   - CloudApiService 分别访问 cloud-backend (Token) 和 IoTDA (控制) 两个域名
// ============================================================

import { http } from '@kit.NetworkKit';
import { BusinessError } from '@ohos.base';
import { Logger } from '../utils/Logger';
import {
  IAMTokenResponse,
  IoTDADeviceItem,
  IoTDADeviceListResponse,
  IoTDAShadowResponse,
  CloudDeviceState,
} from './NetworkTypes';

const TAG = 'CloudApiService';

/**
 * cloud-backend 公网地址（请配置受保护的中继服务）。

 */
const CLOUD_BACKEND_URL = 'https://relay.example.invalid';

/** IoTDA 网关设备标识，用于过滤子设备列表 */
const GATEWAY_ID = 'example_gateway';

// ---- 内部类型 ----

/** cloud-backend /api/v1/cloud/auth 响应体外层 */
interface CloudAuthEnvelope {
  code: number;
  message: string;
  data: IAMTokenResponse;
}

/**
 * 将 snake_case 字符串转换为 camelCase。
 * 例: "power_state" → "powerState"
 */
function snakeToCamel(key: string): string {
  return key.replace(/_([a-z])/g, (_match: string, letter: string): string => letter.toUpperCase());
}

export class CloudApiService {
  private static instance: CloudApiService | null = null;

  private accessToken: string = '';
  private tokenExpiresAt: number = 0;
  private projectId: string = '';
  private endpoint: string = '';

  private constructor() {}

  static getInstance(): CloudApiService {
    if (CloudApiService.instance === null) {
      CloudApiService.instance = new CloudApiService();
    }
    return CloudApiService.instance;
  }

  // ============================================================
  // Token 管理
  // ============================================================

  async fetchToken(): Promise<string> {
    const url: string = `${CLOUD_BACKEND_URL}/api/v1/cloud/auth`;
    Logger.info(TAG, '正在获取 IAM Token');

    const httpRequest: http.HttpRequest = http.createHttp();
    const requestOptions: http.HttpRequestOptions = {
      method: http.RequestMethod.GET,
      header: {
        'Accept': 'application/json',
        'X-Client-Type': 'harmony-app',
      },
      connectTimeout: 5000,
      readTimeout: 8000,
    };

    try {
      const resp: http.HttpResponse = await httpRequest.request(url, requestOptions);

      if (resp.responseCode !== 200) {
        throw new Error(`cloud-backend 返回 HTTP ${resp.responseCode}`);
      }

      const envelope: CloudAuthEnvelope = JSON.parse(resp.result as string) as CloudAuthEnvelope;
      if (!envelope.data || !envelope.data.accessToken) {
        throw new Error('cloud-backend 响应缺少 accessToken');
      }

      this.accessToken = envelope.data.accessToken;
      const expiresIn: number = envelope.data.expiresIn > 0 ? envelope.data.expiresIn : 86400;
      this.tokenExpiresAt = Date.now() + (expiresIn * 1000);
      this.projectId = envelope.data.projectId;
      this.endpoint = envelope.data.endpoint;

      Logger.info(TAG, 'Token 已获取');
      return this.accessToken;
    } finally {
      httpRequest.destroy();
    }
  }

  async ensureToken(): Promise<string> {
    if (!this.accessToken || Date.now() > this.tokenExpiresAt - 3600000) {
      return this.fetchToken();
    }
    return this.accessToken;
  }

  isTokenValid(): boolean {
    return this.accessToken !== '' && Date.now() < this.tokenExpiresAt;
  }

  getEndpoint(): string {
    return this.endpoint;
  }

  // ============================================================
  // IoTDA REST API
  // ============================================================

  async listDevices(): Promise<IoTDADeviceItem[]> {
    await this.ensureToken();

    // 先尝试按网关 ID 过滤
    const gwUrl: string = `${this.endpoint}/v5/iot/${this.projectId}/devices?gateway_id=${GATEWAY_ID}`;
    Logger.info(TAG, `查询云端设备列表 (gateway_id 过滤)`);
    const gwResp = await this.cloudRequest(gwUrl, 'GET') as IoTDADeviceListResponse;
    if (gwResp.devices && gwResp.devices.length > 0) {
      Logger.info(TAG, `网关拓扑查询返回 ${gwResp.devices.length} 台设备`);
      return gwResp.devices;
    }

    // 网关物模型若缺少"子设备管理"能力，拓扑注册会被 IoTDA 静默丢弃，
    // gateway_id 过滤返回空。回退到查询项目内所有设备，客户端自行筛选。
    Logger.info(TAG, `网关拓扑为空，回退查询全部设备`);
    const allUrl: string = `${this.endpoint}/v5/iot/${this.projectId}/devices`;
    const allResp = await this.cloudRequest(allUrl, 'GET') as IoTDADeviceListResponse;
    if (allResp.devices) {
      Logger.info(TAG, `全量查询返回 ${allResp.devices.length} 台设备`);
      return allResp.devices;
    }
    const empty: IoTDADeviceItem[] = [];
    return empty;
  }

  async getDeviceShadow(deviceId: string): Promise<CloudDeviceState> {
    await this.ensureToken();
    const url: string = `${this.endpoint}/v5/iot/${this.projectId}/devices/${deviceId}/shadow`;
    Logger.debug(TAG, '查询设备影子');

    try {
      const resp = await this.cloudRequest(url, 'GET') as IoTDAShadowResponse;

      let shadowState: Record<string, ESObject> = {};

      if (resp.shadow && resp.shadow.length > 0) {
        const reported = resp.shadow[0].reported;
        if (reported && reported.properties) {
          shadowState = this.extractProperties(reported.properties);
        }
      }

      // 影子查询成功说明设备在 IoTDA 中存在（属性上报自动创建或拓扑注册创建），
      // 云端命令下发不依赖设备实时在线（IoTDA 异步队列），视为可远程控制。
      const result: CloudDeviceState = {
        deviceId: deviceId,
        state: shadowState,
        online: true,
      };
      return result;
    } catch (e) {
      const err: BusinessError = e as BusinessError;
      Logger.warn(TAG, '影子查询失败');
      const result: CloudDeviceState = {
        deviceId: deviceId,
        state: {},
        online: false,
      };
      return result;
    }
  }

  async sendCommand(deviceId: string, action: string, params: Record<string, ESObject>): Promise<void> {
    await this.ensureToken();
    const serviceId: string = this.getServiceId(deviceId);
    const url: string = `${this.endpoint}/v5/iot/${this.projectId}/devices/${deviceId}/commands`;
    Logger.info(TAG, '云端下发命令');

    const body: Record<string, ESObject> = {
      'service_id': serviceId as ESObject,
      'command_name': action as ESObject,
      'paras': params as ESObject,
    };

    await this.cloudRequest(url, 'POST', body);
    Logger.info(TAG, `命令已发送到 IoTDA: ${action}`);
  }

  /**
   * 根据 deviceId（短 id）映射到 IoTDA 物联网模型的 service_id。
   */
  getServiceId(deviceIdOrType: string): string {
    if (deviceIdOrType.startsWith('light')) {
      return '灯的开关';
    }
    if (deviceIdOrType.startsWith('door')) {
      return '门锁开关';
    }
    if (deviceIdOrType.startsWith('air_conditioner')) {
      return '空调调节';
    }
    if (deviceIdOrType.startsWith('temp')) {
      return '温湿度传感器';
    }
    Logger.warn(TAG, '未知 deviceId/deviceType');
    return '灯的开关';
  }

  // ============================================================
  // 内部方法
  // ============================================================

  /**
   * 将对象的 snake_case 键转换为 camelCase。
   */
  private keysSnakeToCamel(obj: Record<string, ESObject>): Record<string, ESObject> {
    const result: Record<string, ESObject> = {};
    const keys: string[] = Object.keys(obj);
    for (let i: number = 0; i < keys.length; i++) {
      const camelKey: string = snakeToCamel(keys[i]);
      result[camelKey] = obj[keys[i]];
    }
    return result;
  }

  /**
   * 从 IoTDA 影子 reported.properties 中提取设备属性。
   *
   * IoTDA 网关子设备的影子可能有两种格式：
   *   扁平: { temperature: 25.14, humidity: 74.04 }
   *   嵌套: { "温湿度传感器": { temperature: 25.14, humidity: 74.04 } }
   *
   * 嵌套格式的顶层 key 是 service_id，需要穿透提取。
   */
  private extractProperties(props: Record<string, ESObject>): Record<string, ESObject> {
    const keys: string[] = Object.keys(props);
    // 遍历所有顶层 key，如果某个 value 是非空 object 且不含标量字段则穿透
    let hasNested = false;
    for (let i: number = 0; i < keys.length; i++) {
      const val: ESObject = props[keys[i]];
      if (typeof val === 'object' && val !== null && !Array.isArray(val)) {
        const nestedKeys = Object.keys(val as Record<string, ESObject>);
        if (nestedKeys.length > 0 && typeof (val as Record<string, ESObject>)[nestedKeys[0]] !== 'object') {
          hasNested = true;
          break;
        }
      }
    }
    if (hasNested) {
      // 嵌套格式：合并所有 service 下的属性
      const merged: Record<string, ESObject> = {};
      for (let i: number = 0; i < keys.length; i++) {
        const val: ESObject = props[keys[i]];
        if (typeof val === 'object' && val !== null) {
          const sub: Record<string, ESObject> = val as Record<string, ESObject>;
          const subKeys: string[] = Object.keys(sub);
          for (let j: number = 0; j < subKeys.length; j++) {
            merged[subKeys[j]] = sub[subKeys[j]];
          }
        }
      }
      return this.keysSnakeToCamel(merged);
    }
    return this.keysSnakeToCamel(props);
  }

  /**
   * 发送 HTTPS 请求到 IoTDA。
   * 401 时自动刷新 Token 并重试一次。
   */
  private async cloudRequest(url: string, method: string, body?: Record<string, ESObject>): Promise<Record<string, ESObject>> {
    const httpRequest: http.HttpRequest = http.createHttp();

    let httpMethod: http.RequestMethod;
    if (method === 'POST') {
      httpMethod = http.RequestMethod.POST;
    } else {
      httpMethod = http.RequestMethod.GET;
    }

    const reqHeaders: Record<string, string> = {
      'Accept': 'application/json',
      'Content-Type': 'application/json',
    };
    if (this.accessToken) {
      reqHeaders['X-Auth-Token'] = this.accessToken;
    }

    const requestOptions: http.HttpRequestOptions = {
      method: httpMethod,
      header: reqHeaders,
      connectTimeout: 15000,
      readTimeout: 15000,
    };
    if (body !== undefined && method === 'POST') {
      requestOptions.extraData = JSON.stringify(body);
    }

    try {
      const resp: http.HttpResponse = await httpRequest.request(url, requestOptions);

      if (resp.responseCode === 401) {
        Logger.warn(TAG, '收到 401，刷新 Token 并重试');
        this.accessToken = '';
        this.tokenExpiresAt = 0;
        await this.ensureToken();
        reqHeaders['X-Auth-Token'] = this.accessToken;
        const retryOptions: http.HttpRequestOptions = {
          method: httpMethod,
          header: reqHeaders,
          connectTimeout: 15000,
          readTimeout: 15000,
        };
        if (body !== undefined && method === 'POST') {
          retryOptions.extraData = JSON.stringify(body);
        }
        const retryResp: http.HttpResponse = await httpRequest.request(url, retryOptions);
        if (retryResp.responseCode !== 200 && retryResp.responseCode !== 201) {
          throw new Error(`IoTDA 请求失败 (重试): HTTP ${retryResp.responseCode}`);
        }
        return JSON.parse(retryResp.result as string) as Record<string, ESObject>;
      }

      if (resp.responseCode !== 200 && resp.responseCode !== 201) {
        throw new Error(`IoTDA 请求失败: HTTP ${resp.responseCode}`);
      }

      return JSON.parse(resp.result as string) as Record<string, ESObject>;
    } finally {
      httpRequest.destroy();
    }
  }
}
