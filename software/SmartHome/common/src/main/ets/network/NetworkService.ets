// ============================================================
// common/network/NetworkService.ets
// HTTPS 通信封装（单例模式 + 拦截器链）
//

//
// 核心职责:
//   1. 封装 @ohos.net.http 原生 HTTP 请求
//   2. 请求生命周期: 拦截器前置 → 发送 → 解析 → 拦截器后置
//   3. 统一错误处理与日志记录
//
// 与 Web 版 app.js 中 apiGet/apiPost 模式对齐，
// 增强点: 内置拦截器链、请求耗时统计、HttpRequest 生命周期管理
// ============================================================

import http from '@ohos.net.http';
import { BusinessError } from '@ohos.base';
import { ApiResponse, RequestContext } from './NetworkTypes';
import { RequestInterceptor } from './RequestInterceptor';
import { ResponseInterceptor } from './ResponseInterceptor';
import { Logger } from '../utils/Logger';

const TAG = 'NetworkService';

export class NetworkService {
  private static instance: NetworkService;

  /** 网关基地址，如 "https://192.168.1.100:3443" */
  private baseUrl: string = '';

  /** CA 证书文件路径（用于 HTTPS TLS 服务端证书校验） */
  private caPath: string = '';

  /** 请求拦截器（前置处理） */
  private requestInterceptor: RequestInterceptor;

  /** 响应拦截器（后置处理） */
  private responseInterceptor: ResponseInterceptor;

  private constructor() {
    this.requestInterceptor = new RequestInterceptor();
    this.responseInterceptor = new ResponseInterceptor();
  }

  // ============================================================
  // 单例
  // ============================================================

  static getInstance(): NetworkService {
    if (!NetworkService.instance) {
      NetworkService.instance = new NetworkService();
    }
    return NetworkService.instance;
  }

  // ============================================================
  // 初始化
  // ============================================================

  /**
   * 初始化网关基地址和 CA 证书路径
   *
   * 由 EntryAbility.onCreate() 在发现/配置网关后调用。
   * 未初始化前所有请求将被拒绝。
   *
   * @param baseUrl 网关基地址，如 "https://192.168.1.100:3443"
   * @param caPath 可选，CA 证书文件路径（用于 HTTPS TLS 服务端证书校验）
   */
  init(baseUrl: string, caPath?: string): void {
    this.baseUrl = baseUrl;
    this.caPath = caPath || '';
    Logger.info(TAG, '已初始化');
  }

  /**
   * 判断是否已初始化
   */
  isInitialized(): boolean {
    return this.baseUrl !== '';
  }

  // ============================================================
  // 公开请求方法
  // ============================================================

  /**
   * GET 请求
   *
   * @param path API 路径，如 "/api/v1/devices"
   * @returns ApiResponse<T>
   *
   * 示例:
   *   const res = await NetworkService.getInstance().get<DeviceListResponse>(ApiEndpoints.DEVICES);
   */
  async get<T = ESObject>(path: string): Promise<ApiResponse<T>> {
    return this.request<T>('GET', path);
  }

  /**
   * POST 请求
   *
   * @param path API 路径
   * @param body 请求体（可选）
   * @returns ApiResponse<T>
   *
   * 示例:
   *   const res = await NetworkService.getInstance().post<DeviceActionResponse>(
   *     ApiEndpoints.deviceAction('light_01'),
   *     { action: 'set_power', params: { powerState: 1 } }
   *   );
   */
  async post<T = ESObject>(path: string, body?: ESObject): Promise<ApiResponse<T>> {
    return this.request<T>('POST', path, body);
  }

  /**
   * DELETE 请求
   *
   * @param path API 路径
   * @returns ApiResponse<T>
   */
  async delete<T = ESObject>(path: string): Promise<ApiResponse<T>> {
    return this.request<T>('DELETE', path);
  }

  // ============================================================
  // 核心请求方法
  // ============================================================

  /**
   * 统一请求方法
   *
   * 请求生命周期:
   *   RequestInterceptor.beforeRequest() → http.request() → ResponseInterceptor.afterResponse()
   *
   * @param method HTTP 方法 (GET/POST/DELETE)
   * @param path   API 路径
   * @param body   请求体（仅 POST）
   * @returns 通过拦截器校验后的 ApiResponse
   * @throws NetworkError / Error 当网络错误或业务错误时
   */
  private async request<T>(method: string, path: string, body?: ESObject): Promise<ApiResponse<T>> {
    const startTime: number = Date.now();
    if (!this.baseUrl.startsWith('https://') || !this.caPath) {
      throw new Error('网关请求需要 HTTPS 和 CA 证书');
    }
    const url: string = `${this.baseUrl}${path}`;

    this.ensureInitialized();

    // 1. 请求拦截器前置处理
    const ctx: RequestContext = { method: method, path: path, body: body };
    const requestOptions: RequestContext = this.requestInterceptor.beforeRequest(ctx);

    // 2. 确定 HTTP 方法枚举
    let httpMethod: http.RequestMethod;
    if (method === 'GET') {
      httpMethod = http.RequestMethod.GET;
    } else if (method === 'DELETE') {
      httpMethod = http.RequestMethod.DELETE;
    } else {
      httpMethod = http.RequestMethod.POST;
    }

    // 3. 构建并发送 HTTP 请求
    const httpRequest = http.createHttp();

    // 构建请求头，避免 spread 运算符
    const reqHeaders: Record<string, string> = {
      'Content-Type': 'application/json',
    };
    if (requestOptions.headers) {
      const keys: string[] = Object.keys(requestOptions.headers);
      for (let i: number = 0; i < keys.length; i++) {
        reqHeaders[keys[i]] = requestOptions.headers[keys[i]];
      }
    }

    try {
      const httpReqOptions: http.HttpRequestOptions = {
        method: httpMethod,
        header: reqHeaders,
        extraData: body ? JSON.stringify(body) : undefined,
        expectDataType: http.HttpDataType.STRING,
        connectTimeout: 5000,   // 连接超时 5s
        readTimeout: 10000,      // 读取超时 10s
      };
      if (this.caPath) {
        httpReqOptions.caPath = this.caPath;
      }
      const response = await httpRequest.request(url, httpReqOptions);

      const duration: number = Date.now() - startTime;
      const result: ApiResponse<T> = JSON.parse(response.result as string) as ApiResponse<T>;

      // 4. 响应拦截器后置处理
      const finalResult: ApiResponse<T> = this.responseInterceptor.afterResponse(result, url, duration);

      return finalResult;

    } catch (err) {
      const duration: number = Date.now() - startTime;
      const businessErr = err as BusinessError;

      // 区分网络异常与业务异常
      if (businessErr !== null && businessErr !== undefined && businessErr.name === 'NetworkError') {
        throw new Error(businessErr.message ?? '网络错误'); // 业务异常，已在 ResponseInterceptor 中处理
      }

      // 网络层异常（DNS 解析失败、连接超时、TLS 握手失败等）
      Logger.error(TAG, '网络请求异常');
      throw new Error(`网络请求失败: ${businessErr?.message || '未知错误'}`);

    } finally {
      // 确保释放 HTTP 请求资源
      httpRequest.destroy();
    }
  }

  // ============================================================
  // 私有辅助方法
  // ============================================================

  /**
   * 确保服务已初始化
   */
  private ensureInitialized(): void {
    if (!this.baseUrl) {
      Logger.error(TAG, 'NetworkService 未初始化，请先调用 init(baseUrl)');
      throw new Error('NetworkService 未初始化，请先调用 init(baseUrl)');
    }
  }
}
