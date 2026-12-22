// ============================================================
// common/network/RequestInterceptor.ets
// 请求拦截器（请求前置处理）
//

//
// 在每次 HTTP 请求发送前执行，负责：
//   1. 注入客户端时间戳（请求追踪）
//   2. 注入 APP 版本号
//   3. 注入客户端类型标识
//
// 未来可扩展：注入 Auth Token、设备指纹签名等
// ============================================================

import { RequestContext } from './NetworkTypes';
import { Logger } from '../utils/Logger';

const TAG = 'RequestInterceptor';

export class RequestInterceptor {
  /** APP 版本号 */
  private appVersion: string = '1.0.0';

  /**
   * 请求发送前的拦截处理
   *
   * @param ctx 原始请求上下文
   * @returns 增强后的请求上下文（注入安全与标识头部）
   */
  beforeRequest(ctx: RequestContext): RequestContext {
    const headers: Record<string, string> = {};

    // 先复制已有 headers
    if (ctx.headers) {
      for (const key of Object.keys(ctx.headers)) {
        headers[key] = ctx.headers[key];
      }
    }

    // 注入请求时间戳（当前网关未校验时效）
    headers['X-Request-Timestamp'] = String(Date.now());

    // 注入 APP 版本
    headers['X-App-Version'] = this.appVersion;

    // 注入客户端类型（可用于网关区分来源：harmony-app / web / 第三方）
    headers['X-Client-Type'] = 'harmony-app';

    Logger.debug(TAG, `${ctx.method} | 已注入拦截头部`);

    // ArkTS 严格模式不允许对对象使用 spread 运算符，改为显式赋值
    return {
      method: ctx.method,
      path: ctx.path,
      body: ctx.body,
      headers: headers,
    };
  }
}
