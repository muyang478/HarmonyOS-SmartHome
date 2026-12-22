// ============================================================
// common/network/ResponseInterceptor.ets
// 响应拦截器（响应统一处理）
//

//
// 在每次 HTTP 响应收到后执行，负责：
//   1. 全局 code 校验（200 = 成功，其余按错误处理）
//   2. 错误码 → 用户友好提示映射
//   3. 全局 Toast 通知（通过 EventHub 发送）
//   4. 抛出统一 NetworkError 异常
// ============================================================

import { ApiResponse } from './NetworkTypes';
import { Logger } from '../utils/Logger';
import { EventHub } from '../utils/EventHub';

const TAG = 'ResponseInterceptor';

/**
 * 统一网络异常类
 *
 * 所有网络层错误均通过此类抛出，ViewModel 层统一 catch 处理。
 */
export class NetworkError extends Error {
  /** 业务状态码 */
  code: number;

  constructor(code: number, message: string) {
    super(message);
    this.code = code;
    this.name = 'NetworkError';
  }
}

/**
 * 错误码 → 用户友好提示映射表
 */
const ERROR_MESSAGES: Record<number, string> = {
  400: '请求参数错误',
  401: '未授权，请检查网关配置',
  403: '访问被拒绝',
  404: '设备不存在或已离线',
  408: '请求超时',
  500: '网关内部错误',
  502: '网关与设备通信失败',
  503: '服务暂不可用',
  504: '设备响应超时，请稍后重试',
};

export class ResponseInterceptor {
  /**
   * 响应拦截后置处理
   *
   * @param response 网关返回的 ApiResponse
   * @param url      完整请求 URL（用于日志）
   * @param duration 请求耗时（毫秒）
   * @returns 通过校验的 ApiResponse（仅 code===200 时）
   * @throws NetworkError 当 code !== 200 时
   */
  afterResponse<T>(response: ApiResponse<T>, url: string, duration: number): ApiResponse<T> {
    // 成功响应：直接透传
    if (response.code === 200 || response.code === 201) {
      Logger.info(TAG, '网络请求成功');
      return response;
    }

    // 业务错误码：查找友好提示
    const userMessage: string = ERROR_MESSAGES[response.code]
      || response.message
      || `未知错误 (${response.code})`;

    // 通过 EventHub 发送全局错误提示（供 ToastManager 订阅展示）
    EventHub.getInstance().emit('global:toast', {
      type: 'error',
      message: userMessage,
      code: response.code,
    });

    Logger.warn(TAG, '网络请求失败');

    throw new NetworkError(response.code, userMessage);
  }
}
