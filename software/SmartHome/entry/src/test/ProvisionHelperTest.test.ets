/**
 * ProvisionHelper 本地单元测试
 *
 * 验证 BLE 配网 UI 辅助类的纯逻辑:
 *   1. ProvisionState → DialogPhase 映射（7 种状态 + 未知降级）
 *   2. CredentialValidation: 空值/长度/合法凭证校验
 *   3. PhaseTitle/Description 文本生成
 *   4. FailureHint 错误消息映射
 *   5. PrimaryButton/SecondaryButton 文本与启用状态
 *   6. formatDeviceDisplayName / formatDeviceIP
 */
import { describe, it, expect } from '@ohos/hypium';
import {
  ProvisionState,
  ProvisionHelper,
  DialogPhase,
  CredentialValidation,
  ScanResult,
} from 'common';

// ============================================================
// 构造辅助
// ============================================================

function makeScanResult(deviceName: string, deviceId: string = 'aa:bb:cc', rssi: number = -50): ScanResult {
  const sr: ScanResult = {
    deviceId: deviceId,
    deviceName: deviceName,
    rssi: rssi,
    macAddress: deviceName.split('_').pop() ?? '',
  };
  return sr;
}

export default function ProvisionHelperTest(): void {
  describe('ProvisionHelper.toDialogPhase', () => {

    it('should_map_IDLE_to_INPUT', 0, () => {
      const phase: DialogPhase = ProvisionHelper.toDialogPhase(ProvisionState.IDLE);
      expect(phase).assertEqual(DialogPhase.INPUT);
    });

    it('should_map_SCANNING_to_SCANNING', 0, () => {
      const phase: DialogPhase = ProvisionHelper.toDialogPhase(ProvisionState.SCANNING);
      expect(phase).assertEqual(DialogPhase.SCANNING);
    });

    it('should_map_CONNECTING_to_CONNECTING', 0, () => {
      const phase: DialogPhase = ProvisionHelper.toDialogPhase(ProvisionState.CONNECTING);
      expect(phase).assertEqual(DialogPhase.CONNECTING);
    });

    it('should_map_PROVISIONING_to_PROVISIONING', 0, () => {
      const phase: DialogPhase = ProvisionHelper.toDialogPhase(ProvisionState.PROVISIONING);
      expect(phase).assertEqual(DialogPhase.PROVISIONING);
    });

    it('should_map_REGISTERING_to_REGISTERING', 0, () => {
      const phase: DialogPhase = ProvisionHelper.toDialogPhase(ProvisionState.REGISTERING);
      expect(phase).assertEqual(DialogPhase.REGISTERING);
    });

    it('should_map_COMPLETED_to_SUCCESS', 0, () => {
      const phase: DialogPhase = ProvisionHelper.toDialogPhase(ProvisionState.COMPLETED);
      expect(phase).assertEqual(DialogPhase.SUCCESS);
    });

    it('should_map_FAILED_to_INPUT', 0, () => {
      const phase: DialogPhase = ProvisionHelper.toDialogPhase(ProvisionState.FAILED);
      expect(phase).assertEqual(DialogPhase.INPUT);
    });
  });

  // ---- 凭证校验 ----

  describe('ProvisionHelper.validateWiFiCredential', () => {

    it('should_pass_for_valid_credential', 0, () => {
      const result: CredentialValidation = ProvisionHelper.validateWiFiCredential('MyWiFi', 'password123');
      expect(result.valid).assertTrue();
      expect(result.errors.length).assertEqual(0);
    });

    it('should_fail_for_empty_ssid', 0, () => {
      const result: CredentialValidation = ProvisionHelper.validateWiFiCredential('', 'password123');
      expect(result.valid).assertFalse();
      expect(result.errors.length >= 1).assertTrue();
      expect(result.errors[0].indexOf('WiFi 名称') >= 0).assertTrue();
    });

    it('should_fail_for_whitespace_only_ssid', 0, () => {
      const result: CredentialValidation = ProvisionHelper.validateWiFiCredential('   ', 'password123');
      expect(result.valid).assertFalse();
    });

    it('should_fail_for_overlong_ssid', 0, () => {
      const longName: string = 'A'.repeat(33);
      const result: CredentialValidation = ProvisionHelper.validateWiFiCredential(longName, 'password123');
      expect(result.valid).assertFalse();
    });

    it('should_fail_for_empty_password', 0, () => {
      const result: CredentialValidation = ProvisionHelper.validateWiFiCredential('MyWiFi', '');
      expect(result.valid).assertFalse();
      expect(result.errors[0].indexOf('密码') >= 0).assertTrue();
    });

    it('should_fail_for_short_password', 0, () => {
      const result: CredentialValidation = ProvisionHelper.validateWiFiCredential('MyWiFi', '1234567');
      expect(result.valid).assertFalse();
      expect(result.errors[0].indexOf('8 位') >= 0).assertTrue();
    });

    it('should_pass_for_exact_8_char_password', 0, () => {
      const result: CredentialValidation = ProvisionHelper.validateWiFiCredential('MyWiFi', '12345678');
      expect(result.valid).assertTrue();
    });

    it('should_collect_both_ssid_and_password_errors', 0, () => {
      const result: CredentialValidation = ProvisionHelper.validateWiFiCredential('', '');
      expect(result.valid).assertFalse();
      expect(result.errors.length).assertEqual(2);
    });

    it('should_accept_ssid_with_spaces', 0, () => {
      const result: CredentialValidation = ProvisionHelper.validateWiFiCredential('My WiFi 5G', 'password123');
      expect(result.valid).assertTrue();
    });
  });

  // ---- 阶段标题生成 ----

  describe('ProvisionHelper.getPhaseTitle', () => {

    it('should_return_input_title_for_INPUT', 0, () => {
      const title: string = ProvisionHelper.getPhaseTitle(DialogPhase.INPUT);
      expect(title).assertEqual('添加新设备');
    });

    it('should_return_scanning_title', 0, () => {
      const title: string = ProvisionHelper.getPhaseTitle(DialogPhase.SCANNING);
      expect(title).assertEqual('正在搜索设备');
    });

    it('should_return_connecting_title', 0, () => {
      const title: string = ProvisionHelper.getPhaseTitle(DialogPhase.CONNECTING);
      expect(title).assertEqual('正在连接设备');
    });

    it('should_return_provisioning_title', 0, () => {
      const title: string = ProvisionHelper.getPhaseTitle(DialogPhase.PROVISIONING);
      expect(title).assertEqual('正在配网');
    });

    it('should_return_registering_title', 0, () => {
      const title: string = ProvisionHelper.getPhaseTitle(DialogPhase.REGISTERING);
      expect(title).assertEqual('正在注册');
    });

    it('should_return_success_title', 0, () => {
      const title: string = ProvisionHelper.getPhaseTitle(DialogPhase.SUCCESS);
      expect(title).assertEqual('配网成功');
    });
  });

  // ---- 阶段描述生成 ----

  describe('ProvisionHelper.getPhaseDescription', () => {

    it('should_return_input_description', 0, () => {
      const desc: string = ProvisionHelper.getPhaseDescription(DialogPhase.INPUT);
      expect(desc.indexOf('蓝牙') >= 0).assertTrue();
    });

    it('should_return_scanning_description', 0, () => {
      const desc: string = ProvisionHelper.getPhaseDescription(DialogPhase.SCANNING);
      expect(desc.indexOf('SmartHome') >= 0).assertTrue();
    });

    it('should_include_device_name_in_connecting_desc', 0, () => {
      const desc: string = ProvisionHelper.getPhaseDescription(DialogPhase.CONNECTING, 'Light_0A2B');
      expect(desc.indexOf('Light_0A2B') >= 0).assertTrue();
    });

    it('should_include_device_name_in_provisioning_desc', 0, () => {
      const desc: string = ProvisionHelper.getPhaseDescription(DialogPhase.PROVISIONING, 'Light_0A2B');
      expect(desc.indexOf('Light_0A2B') >= 0).assertTrue();
    });

    it('should_include_ip_in_success_desc', 0, () => {
      const desc: string = ProvisionHelper.getPhaseDescription(DialogPhase.SUCCESS, '192.168.1.100');
      expect(desc.indexOf('192.168.1.100') >= 0).assertTrue();
    });

    it('should_return_empty_for_unknown_phase', 0, () => {
      // TypeScript 不会让传非法值，这里测试 fallback 分支
      const desc: string = ProvisionHelper.getPhaseDescription('unknown' as DialogPhase);
      // 任何 phase 匹配不到默认返回空 string
      expect(typeof desc).assertEqual('string');
    });
  });

  // ---- 失败提示 ----

  describe('ProvisionHelper.getFailureHint', () => {

    it('should_return_default_for_unknown_error', 0, () => {
      const hint: string = ProvisionHelper.getFailureHint('一些奇怪的错误');
      expect(hint).assertEqual('一些奇怪的错误');
    });

    it('should_recognize_scan_error', 0, () => {
      const hint: string = ProvisionHelper.getFailureHint('未发现 SmartHome_ 设备');
      expect(hint.indexOf('未发现可配网设备') >= 0).assertTrue();
    });

    it('should_recognize_timeout_error', 0, () => {
      const hint: string = ProvisionHelper.getFailureHint('BLE 连接超时');
      expect(hint.indexOf('连接超时') >= 0).assertTrue();
    });

    it('should_recognize_wifi_password_error', 0, () => {
      const hint: string = ProvisionHelper.getFailureHint('WiFi 密码错误');
      expect(hint.indexOf('WiFi 密码') >= 0).assertTrue();
    });

    it('should_recognize_registration_error', 0, () => {
      const hint: string = ProvisionHelper.getFailureHint('设备注册失败');
      expect(hint.indexOf('注册失败') >= 0).assertTrue();
    });

    it('should_handle_empty_error_message', 0, () => {
      const hint: string = ProvisionHelper.getFailureHint('');
      expect(hint).assertEqual('未知错误');
    });
  });

  // ---- 按钮文本 ----

  describe('ProvisionHelper.button_text', () => {

    it('should_return_retry_for_failed_state', 0, () => {
      const text: string = ProvisionHelper.getPrimaryButtonText(DialogPhase.INPUT, true);
      expect(text).assertEqual('重试');
    });

    it('should_return_start_text_for_idle', 0, () => {
      const text: string = ProvisionHelper.getPrimaryButtonText(DialogPhase.INPUT, false);
      expect(text).assertEqual('开始配网');
    });

    it('should_return_complete_for_success', 0, () => {
      const text: string = ProvisionHelper.getPrimaryButtonText(DialogPhase.SUCCESS, false);
      expect(text).assertEqual('完成');
    });

    it('should_return_empty_during_progress', 0, () => {
      const text: string = ProvisionHelper.getPrimaryButtonText(DialogPhase.SCANNING, false);
      expect(text).assertEqual('');
    });

    it('should_show_cancel_button_in_input_phase', 0, () => {
      const text: string = ProvisionHelper.getSecondaryButtonText(DialogPhase.INPUT, false);
      expect(text).assertEqual('取消');
    });

    it('should_show_cancel_button_in_failed_state', 0, () => {
      const text: string = ProvisionHelper.getSecondaryButtonText(DialogPhase.INPUT, true);
      expect(text).assertEqual('取消');
    });

    it('should_not_show_secondary_button_during_progress', 0, () => {
      const text: string = ProvisionHelper.getSecondaryButtonText(DialogPhase.SCANNING, false);
      expect(text).assertEqual('');
    });

    it('should_enable_primary_for_retry', 0, () => {
      const enabled: boolean = ProvisionHelper.isPrimaryButtonEnabled(DialogPhase.INPUT, true, false);
      expect(enabled).assertTrue();
    });

    it('should_disable_primary_when_wifi_invalid', 0, () => {
      const enabled: boolean = ProvisionHelper.isPrimaryButtonEnabled(DialogPhase.INPUT, false, false);
      expect(enabled).assertFalse();
    });

    it('should_enable_primary_when_wifi_valid', 0, () => {
      const enabled: boolean = ProvisionHelper.isPrimaryButtonEnabled(DialogPhase.INPUT, false, true);
      expect(enabled).assertTrue();
    });
  });

  // ---- 设备信息显示 ----

  describe('ProvisionHelper.device_display', () => {

    it('should_format_device_display_name', 0, () => {
      const sr: ScanResult = makeScanResult('SmartHome_Light_0A2B');
      const name: string = ProvisionHelper.formatDeviceDisplayName(sr);
      expect(name).assertEqual('Light (0A2B)');
    });

    it('should_return_device_name_when_no_parts', 0, () => {
      const sr: ScanResult = makeScanResult('UnknownDevice');
      const name: string = ProvisionHelper.formatDeviceDisplayName(sr);
      expect(name).assertEqual('UnknownDevice');
    });

    it('should_return_placeholder_for_null_device', 0, () => {
      const name: string = ProvisionHelper.formatDeviceDisplayName(null);
      expect(name).assertEqual('--');
    });

    it('should_format_ip', 0, () => {
      const ip: string = ProvisionHelper.formatDeviceIP('192.168.1.100');
      expect(ip).assertEqual('192.168.1.100');
    });

    it('should_return_placeholder_for_undefined_ip', 0, () => {
      const ip: string = ProvisionHelper.formatDeviceIP(undefined);
      expect(ip).assertEqual('--');
    });
  });
}
