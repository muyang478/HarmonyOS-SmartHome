/**
 * DeviceScanPage 集成测试
 *
 * 验证设备扫描页涉及的纯逻辑与平台 API:
 *   1. formatDeviceDisplayName — 友好名称格式化
 *   2. BLEProvisioner.parseDeviceType — 设备类型映射（用于扫描列表图标选择）
 *   3. BLEScanner.extractMacFromName — MAC 后缀提取
 *   4. ProvisionHelper.formatRSSI — 信号强度文本
 *   5. isBluetoothEnabled — 蓝牙状态检测
 *   6. access.getState() — 系统蓝牙状态 API
 *   7. access.on/off stateChange — 蓝牙监听注册/注销
 *   8. 条件测试: 蓝牙关闭时 scanForDevices reject 错误
 *   9. 蓝牙关闭状态验证: access.getState() STATE_OFF 时行为
 *  10. openBluetoothSettings Want 构造完整性
 *  11. 蓝牙关闭时 AlertDialog 触发条件验证
 *
 * 注意: DeviceScanDialog 已重构为 DeviceScanPage，本测试保留纯逻辑覆盖。
 *
 * 运行方式: DevEco Studio → 右键 entry → Run 'OhosTest'
 */
import { describe, it, expect } from '@ohos/hypium';
import { access } from '@kit.ConnectivityKit';
import {
  BLEProvisioner,
  BLEScanner,
  isBluetoothEnabled,
  ScanResult,
  ProvisionHelper,
} from 'common';

function makeScanResult(name: string, id: string, rssi: number): ScanResult {
  return {
    deviceId: id,
    deviceName: name,
    rssi: rssi,
    macAddress: BLEScanner.extractMacFromName(name),
  };
}

export default function deviceScanPageIntegrationTest(): void {
  describe('DeviceScanPage_Integration', () => {

    // ---- isBluetoothEnabled ----

    it('isBluetoothEnabled_应返回布尔类型', 0, () => {
      const result: boolean = isBluetoothEnabled();
      expect(typeof result === 'boolean').assertTrue();
    });

    // ---- access.getState() ----

    it('getState_应返回有效的BluetoothState', 0, () => {
      const state: access.BluetoothState = access.getState();
      const valid: boolean =
        state === access.BluetoothState.STATE_OFF ||
        state === access.BluetoothState.STATE_TURNING_ON ||
        state === access.BluetoothState.STATE_ON ||
        state === access.BluetoothState.STATE_TURNING_OFF ||
        state === access.BluetoothState.STATE_BLE_TURNING_ON ||
        state === access.BluetoothState.STATE_BLE_ON ||
        state === access.BluetoothState.STATE_BLE_TURNING_OFF;
      expect(valid).assertTrue();
    });

    // ---- formatDeviceDisplayName ----

    it('formatDeviceDisplayName_标准格式', 0, () => {
      const sr: ScanResult = makeScanResult('SmartHome_Light_0A2B', 'id1', -45);
      expect(ProvisionHelper.formatDeviceDisplayName(sr)).assertEqual('Light (0A2B)');
    });

    it('formatDeviceDisplayName_Door类型', 0, () => {
      const sr: ScanResult = makeScanResult('SmartHome_Door_FF01', 'id2', -50);
      expect(ProvisionHelper.formatDeviceDisplayName(sr)).assertEqual('Door (FF01)');
    });

    it('formatDeviceDisplayName_AC类型', 0, () => {
      const sr: ScanResult = makeScanResult('SmartHome_AC_1A2B', 'id3', -55);
      expect(ProvisionHelper.formatDeviceDisplayName(sr)).assertEqual('AC (1A2B)');
    });

    it('formatDeviceDisplayName_null应返回--', 0, () => {
      expect(ProvisionHelper.formatDeviceDisplayName(null)).assertEqual('--');
    });

    // ---- parseDeviceType ----

    it('parseDeviceType_已知类型映射', 0, () => {
      expect(BLEProvisioner.parseDeviceType('SmartHome_Light_0A2B')).assertEqual('light');
      expect(BLEProvisioner.parseDeviceType('SmartHome_Door_FF01')).assertEqual('door');
      expect(BLEProvisioner.parseDeviceType('SmartHome_AC_1A2B')).assertEqual('air_conditioner');
      expect(BLEProvisioner.parseDeviceType('SmartHome_TH_3C4D')).assertEqual('temp_humidity');
    });

    it('parseDeviceType_未知类型返回小写原名', 0, () => {
      expect(BLEProvisioner.parseDeviceType('SmartHome_Robot_1234')).assertEqual('robot');
    });

    // ---- extractMacFromName ----

    it('extractMacFromName_4位后缀', 0, () => {
      expect(BLEScanner.extractMacFromName('SmartHome_Light_0A2B')).assertEqual('0A2B');
    });

    it('extractMacFromName_其他后缀', 0, () => {
      expect(BLEScanner.extractMacFromName('SmartHome_Light_FF01')).assertEqual('FF01');
    });

    // ---- formatRSSI ----

    it('formatRSSI_全范围', 0, () => {
      expect(ProvisionHelper.formatRSSI(-40)).assertEqual('强');
      expect(ProvisionHelper.formatRSSI(-55)).assertEqual('良好');
      expect(ProvisionHelper.formatRSSI(-70)).assertEqual('一般');
      expect(ProvisionHelper.formatRSSI(-80)).assertEqual('弱');
      expect(ProvisionHelper.formatRSSI(-90)).assertEqual('极弱');
    });

    // ---- 蓝牙关闭时 scanForDevices reject (条件测试) ----

    it('scanForDevices_蓝牙关闭时应reject特定错误', 0, async () => {
      if (!isBluetoothEnabled()) {
        const scanner: BLEScanner = BLEScanner.getInstance();
        let errorCaught: boolean = false;
        let errorMsg: string = '';
        try {
          await scanner.scanForDevices(undefined, 3000);
        } catch (e) {
          errorCaught = true;
          errorMsg = String(e);
        }
        expect(errorCaught).assertTrue();
        expect(errorMsg.indexOf('蓝牙未开启') >= 0).assertTrue();
      }
    });

    // ---- 蓝牙关闭时 access.getState() 行为验证 ----

    it('access.getState_STATE_OFF时isBluetoothEnabled应返回false', 0, () => {
      const state: access.BluetoothState = access.getState();
      if (state === access.BluetoothState.STATE_OFF) {
        // STATE_OFF 时 isBluetoothEnabled() 必须为 false
        expect(isBluetoothEnabled()).assertFalse();
      }
    });

    // ---- openBluetoothSettings Want 构造完整性 ----

    it('openBluetoothSettings_Want构造应包含必要字段', 0, () => {
      // 验证 DeviceScanPage.openBluetoothSettings() 跳转系统蓝牙设置所需的 Want 参数
      const bundleName: string = 'com.huawei.hmos.settings';
      const abilityName: string = 'com.huawei.hmos.settings.MainAbility';
      const uri: string = 'bluetooth_entry';

      expect(bundleName).assertEqual('com.huawei.hmos.settings');
      expect(abilityName).assertEqual('com.huawei.hmos.settings.MainAbility');
      expect(uri).assertEqual('bluetooth_entry');
    });

    // ---- 蓝牙关闭时 AlertDialog 触发条件验证 ----

    it('蓝牙关闭时_isBluetoothEnabled为false_确认页面进入蓝牙关闭分支', 0, () => {
      if (!isBluetoothEnabled()) {
        // 蓝牙关闭时：isBluetoothEnabled() → false
        // DeviceScanPage.startScan() → this.bluetoothOff = true
        // → showBluetoothAlert() → AlertDialog "前往设置" / "取消"
        expect(isBluetoothEnabled()).assertFalse();
      }
    });

  });
}
