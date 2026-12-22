// ============================================================
// common/ble/ProvisionHelper.ets
// BLE 配网 UI 辅助类（纯逻辑）
//

//
// 核心职责:
//   1. DialogPhase 枚举 — 将 ProvisionState 映射为 UI 展示阶段
//   2. 凭证校验 — WiFi SSID / 密码合法性检查
//   3. 状态文本生成 — 根据阶段返回标题、描述文案
//   4. 按钮文本生成 — 根据阶段返回底部按钮文案
//
// 抽取纯逻辑可直接单元测试，ProvisionDialog @Component 仅做 UI 渲染。
// ============================================================

import { ProvisionState } from './BLEProvisioner';
import { ScanResult } from './BLETypes';

// ============================================================
// 弹窗阶段枚举
//   IDLE + FAILED 统一为一个"准备"阶段
//   COMPLETED 是独立成功阶段
// ============================================================

/**
 * 配网弹窗 UI 阶段
 *
 * 抽取自 ProvisionState，合并 IDLE/FAILED 为 INPUT 阶段
 * （二者共用 WiFi 输入表单，仅按钮文案不同）。
 */
export enum DialogPhase {
  /** WiFi 凭证输入阶段 (IDLE / FAILED) */
  INPUT      = 'input',
  /** 设备扫描中 */
  SCANNING   = 'scanning',
  /** BLE 连接中 */
  CONNECTING = 'connecting',
  /** 凭证下发中 */
  PROVISIONING = 'provisioning',
  /** 网关注册中 */
  REGISTERING  = 'registering',
  /** 配网成功 */
  SUCCESS    = 'success',
}

// ============================================================
// 凭证校验
// ============================================================

export interface CredentialValidation {
  valid: boolean;
  errors: string[];
}

/**
 * 配网 UI 辅助类
 */
export class ProvisionHelper {

  // ---- 阶段映射 ----

  /**
   * ProvisionState → DialogPhase 映射
   */
  static toDialogPhase(state: ProvisionState): DialogPhase {
    switch (state) {
      case ProvisionState.IDLE:
        return DialogPhase.INPUT;
      case ProvisionState.SCANNING:
        return DialogPhase.SCANNING;
      case ProvisionState.CONNECTING:
        return DialogPhase.CONNECTING;
      case ProvisionState.PROVISIONING:
        return DialogPhase.PROVISIONING;
      case ProvisionState.REGISTERING:
        return DialogPhase.REGISTERING;
      case ProvisionState.COMPLETED:
        return DialogPhase.SUCCESS;
      case ProvisionState.FAILED:
        return DialogPhase.INPUT;
      default:
        return DialogPhase.INPUT;
    }
  }

  // ---- 凭证校验 ----

  /**
   * 校验 WiFi 凭证输入
   *
   * @returns CredentialValidation 结果，包含 valid 标志和错误列表
   */
  static validateWiFiCredential(ssid: string, password: string): CredentialValidation {
    const errors: string[] = [];

    if (!ssid || ssid.trim().length === 0) {
      errors.push('WiFi 名称不能为空');
    } else if (ssid.trim().length > 32) {
      errors.push('WiFi 名称不能超过 32 个字符');
    }

    if (!password || password.length === 0) {
      errors.push('WiFi 密码不能为空');
    } else if (password.length < 8) {
      errors.push('WiFi 密码长度至少为 8 位');
    } else if (password.length > 63) {
      errors.push('WiFi 密码长度不能超过 63 位');
    }

    return { valid: errors.length === 0, errors: errors };
  }

  // ---- 状态文本生成 ----

  /**
   * 获取阶段对应的标题文本
   */
  static getPhaseTitle(phase: DialogPhase): string {
    switch (phase) {
      case DialogPhase.INPUT:
        return '添加新设备';
      case DialogPhase.SCANNING:
        return '正在搜索设备';
      case DialogPhase.CONNECTING:
        return '正在连接设备';
      case DialogPhase.PROVISIONING:
        return '正在配网';
      case DialogPhase.REGISTERING:
        return '正在注册';
      case DialogPhase.SUCCESS:
        return '配网成功';
      default:
        return '添加新设备';
    }
  }

  /**
   * 获取阶段对应的描述文本
   */
  static getPhaseDescription(phase: DialogPhase, detail?: string): string {
    switch (phase) {
      case DialogPhase.INPUT:
        return '通过蓝牙将设备接入家庭网络';
      case DialogPhase.SCANNING:
        return '正在搜索附近的 SmartHome 设备，请确保设备已通电并进入配网模式';
      case DialogPhase.CONNECTING:
        return detail
          ? `正在与 ${detail} 建立蓝牙连接...`
          : '正在与已选设备建立蓝牙连接...';
      case DialogPhase.PROVISIONING:
        return detail
          ? `正在向 ${detail} 下发 WiFi 凭证与加密密钥...`
          : '正在下发 WiFi 凭证与加密密钥...';
      case DialogPhase.REGISTERING:
        return '设备入网成功，正在向网关注册...';
      case DialogPhase.SUCCESS:
        return detail
          ? `设备已成功接入家庭网络，IP 地址: ${detail}`
          : '设备已成功接入家庭网络';
      default:
        return '';
    }
  }

  /**
   * 获取错误阶段显示的提示文本
   */
  static getFailureHint(errorMessage: string): string {
    if (!errorMessage) {
      return '未知错误';
    }
    if (errorMessage.indexOf('未发现') >= 0 || errorMessage.indexOf('扫描') >= 0) {
      return '未发现可配网设备，请确认设备已通电并进入配网模式后重试';
    }
    if (errorMessage.indexOf('连接') >= 0 && errorMessage.indexOf('超时') >= 0) {
      return '设备连接超时，请尝试靠近设备后重试';
    }
    if (errorMessage.indexOf('密码') >= 0 || errorMessage.indexOf('WiFi') >= 0) {
      return 'WiFi 连接失败，请检查 WiFi 密码是否正确后重试';
    }
    if (errorMessage.indexOf('注册') >= 0) {
      return '设备已配网但注册失败，请检查网关是否运行后重试';
    }
    return errorMessage;
  }

  // ---- 按钮文本 ----

  /**
   * 获取主按钮文本
   */
  static getPrimaryButtonText(phase: DialogPhase, isFailed: boolean): string {
    if (isFailed) {
      return '重试';
    }
    if (phase === DialogPhase.INPUT) {
      return '开始配网';
    }
    if (phase === DialogPhase.SUCCESS) {
      return '完成';
    }
    return '';
  }

  /**
   * 获取次按钮文本（取消按钮）
   */
  static getSecondaryButtonText(phase: DialogPhase, isFailed: boolean): string {
    if (phase === DialogPhase.INPUT || isFailed) {
      return '取消';
    }
    return '';
  }

  /**
   * 判断主按钮是否可用
   */
  static isPrimaryButtonEnabled(phase: DialogPhase, isFailed: boolean, wifiValid: boolean): boolean {
    if (isFailed) {
      return true; // 重试始终可用
    }
    if (phase === DialogPhase.INPUT) {
      return wifiValid; // 凭证未通过校验时按钮灰色
    }
    return false; // 进行中阶段显示进度，不显示按钮
  }

  // ---- 设备信息显示 ----

  /**
   * 格式化设备名称为友好显示名
   *
   * SmartHome_Light_0A2B → Light (0A2B)
   */
  static formatDeviceDisplayName(scanResult: ScanResult | null): string {
    if (!scanResult) {
      return '--';
    }
    const parts: string[] = scanResult.deviceName.split('_');
    if (parts.length >= 3) {
      return `${parts[1]} (${parts[2]})`;
    }
    return scanResult.deviceName;
  }

  /**
   * 格式化设备 IP 为显示文本
   */
  static formatDeviceIP(ip: string | undefined): string {
    return ip || '--';
  }

  /**
   * 格式化 RSSI 信号强度为可读文本
   */
  static formatRSSI(rssi: number): string {
    if (rssi >= -50) return '强';
    if (rssi >= -65) return '良好';
    if (rssi >= -75) return '一般';
    if (rssi >= -85) return '弱';
    return '极弱';
  }
}
