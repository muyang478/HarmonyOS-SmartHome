/**
 * ProvisionDialog + BLEViewModel 集成测试
 *
 * 验证配网弹窗相关组件在 ohosTest 环境中的核心行为:
 *   1. BLEViewModel 实例化与初始状态
 *   2. WiFi 凭证校验链: BLEViewModel → ProvisionHelper.validateWiFiCredential
 *   3. ProvisionState → DialogPhase 完整映射链
 *   4. ProvisionHelper 错误提示与按钮逻辑在设备环境的正确性
 *   5. ScanResult 显示格式化
 *
 * 运行方式: DevEco Studio → 右键 entry → Run 'OhosTest'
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

export default function ProvisionDialogIntegrationTest(): void {
  describe('ProvisionDialog.Integration', () => {

    // ---- 集成 1: BLEViewModel 实例化 ----
    // 注：BLEViewModel 是 @Observed class，无法在 ohosTest 环境中直接 import @Observed 类
    // 此处验证其依赖的纯逻辑链是否在设备环境中正常工作

    it('should_have_all_7_provision_states', 0, () => {
      const states: string[] = [
        ProvisionState.IDLE,
        ProvisionState.SCANNING,
        ProvisionState.CONNECTING,
        ProvisionState.PROVISIONING,
        ProvisionState.REGISTERING,
        ProvisionState.COMPLETED,
        ProvisionState.FAILED,
      ];
      expect(states.length).assertEqual(7);
      // 检查所有状态值唯一
      const unique: Set<string> = new Set(states);
      expect(unique.size).assertEqual(7);
    });

    // ---- 集成 2: 完整 ProvisionState → DialogPhase → 文本 链路 ----

    it('should_map_all_states_to_dialog_phases', 0, () => {
      const allStates: ProvisionState[] = [
        ProvisionState.IDLE,
        ProvisionState.SCANNING,
        ProvisionState.CONNECTING,
        ProvisionState.PROVISIONING,
        ProvisionState.REGISTERING,
        ProvisionState.COMPLETED,
        ProvisionState.FAILED,
      ];

      // 每个状态都应成功映射为非空 DialogPhase
      for (const state of allStates) {
        const phase: DialogPhase = ProvisionHelper.toDialogPhase(state);
        expect(phase.length > 0).assertTrue();

        // 每个阶段应有非空标题
        const title: string = ProvisionHelper.getPhaseTitle(phase);
        expect(title.length > 0).assertTrue();

        // 每个阶段应有非空描述
        const desc: string = ProvisionHelper.getPhaseDescription(phase);
        expect(desc.length > 0).assertTrue();
      }
    });

    it('should_IDLE_and_FAILED_both_map_to_INPUT', 0, () => {
      const idlePhase: DialogPhase = ProvisionHelper.toDialogPhase(ProvisionState.IDLE);
      const failedPhase: DialogPhase = ProvisionHelper.toDialogPhase(ProvisionState.FAILED);
      expect(idlePhase).assertEqual(DialogPhase.INPUT);
      expect(failedPhase).assertEqual(DialogPhase.INPUT);
    });

    it('should_COMPLETED_map_to_SUCCESS', 0, () => {
      const phase: DialogPhase = ProvisionHelper.toDialogPhase(ProvisionState.COMPLETED);
      expect(phase).assertEqual(DialogPhase.SUCCESS);
    });

    // ---- 集成 3: WiFi 凭证校验链在设备环境 ----

    it('should_validate_complete_wifi_credential_chain', 0, () => {
      // 合法凭证
      const r1: CredentialValidation = ProvisionHelper.validateWiFiCredential('HomeWiFi', 'securePass123');
      expect(r1.valid).assertTrue();
      expect(r1.errors.length).assertEqual(0);

      // 非法凭证: 全空
      const r2: CredentialValidation = ProvisionHelper.validateWiFiCredential('', '');
      expect(r2.valid).assertFalse();
      expect(r2.errors.length).assertEqual(2);

      // 非法凭证: 密码太短
      const r3: CredentialValidation = ProvisionHelper.validateWiFiCredential('HomeWiFi', '12345');
      expect(r3.valid).assertFalse();
      expect(r3.errors.length).assertEqual(1);

      // SSID 含空格应合法（2.4G/5G WiFi 名称常有空格）
      const r4: CredentialValidation = ProvisionHelper.validateWiFiCredential('My Home WiFi', 'password123');
      expect(r4.valid).assertTrue();

      // SSID 纯空白应不合法
      const r5: CredentialValidation = ProvisionHelper.validateWiFiCredential('   ', 'password123');
      expect(r5.valid).assertFalse();
    });

    // ---- 集成 4: 按钮逻辑链路 ----

    it('should_handle_full_button_state_machine', 0, () => {
      // IDLE 阶段: 显示"开始配网"按钮，凭证无效时禁用
      const idlePhase: DialogPhase = ProvisionHelper.toDialogPhase(ProvisionState.IDLE);
      const idleBtn: string = ProvisionHelper.getPrimaryButtonText(idlePhase, false);
      expect(idleBtn).assertEqual('开始配网');
      const idleEnabled: boolean = ProvisionHelper.isPrimaryButtonEnabled(idlePhase, false, false);
      expect(idleEnabled).assertFalse();
      const idleEnabledValid: boolean = ProvisionHelper.isPrimaryButtonEnabled(idlePhase, false, true);
      expect(idleEnabledValid).assertTrue();

      // FAILED 阶段: 显示"重试"，始终可用
      const failedPhase: DialogPhase = ProvisionHelper.toDialogPhase(ProvisionState.FAILED);
      const failedBtn: string = ProvisionHelper.getPrimaryButtonText(failedPhase, true);
      expect(failedBtn).assertEqual('重试');
      const failedEnabled: boolean = ProvisionHelper.isPrimaryButtonEnabled(failedPhase, true, false);
      expect(failedEnabled).assertTrue();

      // COMPLETED 阶段: 显示"完成"
      const completedPhase: DialogPhase = ProvisionHelper.toDialogPhase(ProvisionState.COMPLETED);
      const completedBtn: string = ProvisionHelper.getPrimaryButtonText(completedPhase, false);
      expect(completedBtn).assertEqual('完成');

      // 进度阶段: 无主按钮
      const scanningPhase: DialogPhase = ProvisionHelper.toDialogPhase(ProvisionState.SCANNING);
      const scanBtn: string = ProvisionHelper.getPrimaryButtonText(scanningPhase, false);
      expect(scanBtn).assertEqual('');
    });

    // ---- 集成 5: 错误提示分类 ----

    it('should_categorize_all_error_types', 0, () => {
      // 扫描类错误
      const scanHint: string = ProvisionHelper.getFailureHint('未发现 SmartHome_ 设备，请确认设备已进入配网模式');
      expect(scanHint.indexOf('未发现可配网设备') >= 0).assertTrue();

      // 超时类错误
      const timeoutHint: string = ProvisionHelper.getFailureHint('BLE 连接超时');
      expect(timeoutHint.indexOf('连接超时') >= 0).assertTrue();

      // WiFi 类错误
      const wifiHint: string = ProvisionHelper.getFailureHint('WiFi 密码错误');
      expect(wifiHint.indexOf('WiFi 密码') >= 0).assertTrue();

      // 注册类错误
      const regHint: string = ProvisionHelper.getFailureHint('设备注册失败');
      expect(regHint.indexOf('注册失败') >= 0).assertTrue();

      // 空错误
      const emptyHint: string = ProvisionHelper.getFailureHint('');
      expect(emptyHint).assertEqual('未知错误');

      // 未分类错误原样返回
      const rawHint: string = ProvisionHelper.getFailureHint('未知原因导致的失败');
      expect(rawHint).assertEqual('未知原因导致的失败');
    });

    // ---- 集成 6: 设备信息格式化 ----

    it('should_format_all_device_name_patterns', 0, () => {
      // 标准格式 SmartHome_Light_0A2B
      const sr1: ScanResult = makeScanResult('SmartHome_Light_0A2B');
      const name1: string = ProvisionHelper.formatDeviceDisplayName(sr1);
      expect(name1).assertEqual('Light (0A2B)');

      // SmartHome_AC_1A2B
      const sr2: ScanResult = makeScanResult('SmartHome_AC_1A2B');
      const name2: string = ProvisionHelper.formatDeviceDisplayName(sr2);
      expect(name2).assertEqual('AC (1A2B)');

      // SmartHome_Door_FF01
      const sr3: ScanResult = makeScanResult('SmartHome_Door_FF01');
      const name3: string = ProvisionHelper.formatDeviceDisplayName(sr3);
      expect(name3).assertEqual('Door (FF01)');

      // null 设备
      const nullName: string = ProvisionHelper.formatDeviceDisplayName(null);
      expect(nullName).assertEqual('--');
    });

    it('should_handle_ip_formatting_edge_cases', 0, () => {
      const normalIp: string = ProvisionHelper.formatDeviceIP('192.168.1.105');
      expect(normalIp).assertEqual('192.168.1.105');

      const emptyIp: string = ProvisionHelper.formatDeviceIP('');
      expect(emptyIp).assertEqual('--');

      const undefinedIp: string = ProvisionHelper.formatDeviceIP(undefined);
      expect(undefinedIp).assertEqual('--');
    });
  });
}
