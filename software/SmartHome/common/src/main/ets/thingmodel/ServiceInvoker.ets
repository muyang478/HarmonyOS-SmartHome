// ============================================================
// common/thingmodel/ServiceInvoker.ets
// 服务调用抽象 — 参数校验 + HTTPS 指令下发
//

//
// 核心职责:
//   1. 封装 HTTPS POST /devices/{deviceId}/action 控制指令
//   2. 参数校验: 必填检查 + 范围检查 + 枚举值有效性检查
//   3. 隔离通信细节，ViewModel 层只需关注业务逻辑
//
// 使用方式:
//   const invoker = new ServiceInvoker('light_01');
//   await invoker.invoke('set_power', { powerState: true }, serviceDef);
//
// 数据流:
//   ViewModel.sendAction() → ServiceInvoker.invoke()
//     → validateParams() → NetworkService.post() → ApiResponse
// ============================================================

import { ServiceDef, ParamDef, PropertyType } from './ThingModelTypes';
import { NetworkService } from '../network/NetworkService';
import { ApiEndpoints } from '../network/ApiEndpoints';
import { ApiResponse } from '../network/NetworkTypes';
import { Logger } from '../utils/Logger';

const TAG = 'ServiceInvoker';

/**
 * 校验错误详情
 */
export interface ValidationError {
  /** 参数 ID */
  paramId: string;
  /** 错误描述 */
  message: string;
}

/**
 * 校验结果
 */
export interface ValidationResult {
  /** 是否通过校验 */
  valid: boolean;
  /** 错误列表 (valid=false 时非空) */
  errors: ValidationError[];
}

/**
 * 服务调用器
 *
 * 每个设备创建一个实例，绑定 deviceId。
 * 参数校验逻辑为纯函数，可独立测试。
 */
export class ServiceInvoker {
  private deviceId: string;

  constructor(deviceId: string) {
    this.deviceId = deviceId;
  }

  // ============================================================
  // 公开方法
  // ============================================================

  /**
   * 调用设备服务（发送控制指令）
   *
   * @param action     服务/动作 ID，如 "set_power"、"set_ac"
   * @param params     参数对象 (camelCase)
   * @param serviceDef 服务定义（用于参数校验，可选）
   * @returns Promise<ApiResponse>
   * @throws Error 参数校验失败或网络请求失败时抛出
   *
   * 示例:
   *   const invoker = new ServiceInvoker('light_01');
   *   await invoker.invoke('set_power', { powerState: true }, serviceDef);
   */
  async invoke(
    action: string,
    params: Record<string, ESObject>,
    serviceDef?: ServiceDef
  ): Promise<ApiResponse<ESObject>> {
    // 1. 参数校验
    if (serviceDef) {
      const validation: ValidationResult = ServiceInvoker.validateParams(params, serviceDef.params);
      if (!validation.valid) {
        const firstError: ValidationError = validation.errors[0];
        const detail: string = validation.errors.map((e: ValidationError) => e.message).join('; ');
        Logger.error(TAG, '参数校验失败');
        throw new Error(`参数校验失败: ${firstError.message}`);
      }
    }

    // 2. 发送 HTTPS POST 请求
    Logger.info(TAG, '正在调用设备服务');

    const response: ApiResponse<ESObject> = await NetworkService.getInstance().post<ESObject>(
      ApiEndpoints.deviceAction(this.deviceId),
      { action: action, params: params }
    );

    return response;
  }

  /**
   * 参数校验（纯函数，公开供测试）
   *
   * 校验规则:
   *   1. 必填检查: required=true 的参数不能为 undefined/null
   *   2. 范围检查: 数值参数不能低于 min 或高于 max
   *   3. 枚举检查: enum 类型的值必须在 enumValues 中
   *   4. 类型检查: 数值类型参数不能为非数字字符串
   *
   * @param params    实际传入的参数
   * @param paramDefs 服务定义的参数列表
   * @returns ValidationResult
   */
  static validateParams(
    params: Record<string, ESObject>,
    paramDefs: ParamDef[]
  ): ValidationResult {
    const errors: ValidationError[] = [];

    for (const def of paramDefs) {
      const value: ESObject | undefined = params[def.id];

      // 1. 必填检查
      if (def.required && (value === undefined || value === null)) {
        const err: ValidationError = {
          paramId: def.id,
          message: `缺少必填参数: ${def.id}`,
        };
        errors.push(err);
        continue; // 继续检查其他参数
      }

      // 值未提供且非必填 → 跳过后续检查
      if (value === undefined || value === null) {
        continue;
      }

      // 2. 数值类型 → 范围检查
      if (ServiceInvoker.isNumericType(def.type)) {
        const num: number = Number(value);
        if (isNaN(num)) {
          const err: ValidationError = {
            paramId: def.id,
            message: `${def.id} 应为数值类型，实际为: ${value}`,
          };
          errors.push(err);
          continue;
        }

        if (def.min !== undefined && num < def.min) {
          const err: ValidationError = {
            paramId: def.id,
            message: `${def.id} 值 ${num} 低于最小值 ${def.min}`,
          };
          errors.push(err);
        }

        if (def.max !== undefined && num > def.max) {
          const err: ValidationError = {
            paramId: def.id,
            message: `${def.id} 值 ${num} 高于最大值 ${def.max}`,
          };
          errors.push(err);
        }
      }

      // 3. 枚举类型 → 枚举值校验
      if (def.type === PropertyType.ENUM && def.enumValues && def.enumValues.length > 0) {
        const matched: boolean = def.enumValues.some((opt) => opt.value === value);
        if (!matched) {
          const err: ValidationError = {
            paramId: def.id,
            message: `${def.id} 枚举值无效: ${value}`,
          };
          errors.push(err);
        }
      }
    }

    const valid: boolean = errors.length === 0;
    const result: ValidationResult = { valid: valid, errors: errors };
    return result;
  }

  // ============================================================
  // 私有辅助
  // ============================================================

  /**
   * 判断是否为数值类型（用于范围检查）
   */
  private static isNumericType(type: PropertyType): boolean {
    return type === PropertyType.RANGE ||
           type === PropertyType.INT ||
           type === PropertyType.FLOAT;
  }
}
