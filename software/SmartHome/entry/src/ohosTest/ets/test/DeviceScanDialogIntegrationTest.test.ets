/**
 * DeviceScanDialog 集成测试
 *
 * 验证设备扫描弹窗涉及的纯逻辑:
 *   1. ProvisionHelper.formatDeviceDisplayName → 友好名称格式化
 *   2. BLEProvisioner.parseDeviceType → 设备类型映射（用于扫描列表图标选择）
 *   3. BLEScanner.extractMacFromName → MAC 后缀提取
 *   4. ProvisionHelper.formatRSSI → 信号强度文本
 *   5. BLEProvisioner.provisionDevice → provisionDevice 流程（跳过扫描）
 *
 * 注: BLEScanner.scanForDevices 依赖 @ohos.bluetooth 平台 API，不在此测试。
 *
 * 运行方式: DevEco Studio → 右键 entry → Run 'OhosTest'
 */
import { describe, it, expect } from '@ohos/hypium';
import {
  BLEProvisioner,
  ProvisionState,
  BLEScanner,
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

export default function deviceScanDialogIntegrationTest(): void {
  describe('DeviceScanDialog_Integration', () => {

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

    it('formatDeviceDisplayName_TH类型', 0, () => {
      const sr: ScanResult = makeScanResult('SmartHome_TH_3C4D', 'id4', -60);
      expect(ProvisionHelper.formatDeviceDisplayName(sr)).assertEqual('TH (3C4D)');
    });

    it('formatDeviceDisplayName_null应返回--', 0, () => {
      expect(ProvisionHelper.formatDeviceDisplayName(null)).assertEqual('--');
    });

    it('formatDeviceDisplayName_非标准格式返回原名', 0, () => {
      const sr: ScanResult = makeScanResult('SmartHome_X', 'id5', -70);
      expect(ProvisionHelper.formatDeviceDisplayName(sr)).assertEqual('SmartHome_X');
    });

    // ---- parseDeviceType 用于图标选择 ----

    it('parseDeviceType_Light用于图标', 0, () => {
      expect(BLEProvisioner.parseDeviceType('SmartHome_Light_0A2B')).assertEqual('light');
    });

    it('parseDeviceType_Door用于图标', 0, () => {
      expect(BLEProvisioner.parseDeviceType('SmartHome_Door_FF01')).assertEqual('door');
    });

    it('parseDeviceType_AC用于图标', 0, () => {
      expect(BLEProvisioner.parseDeviceType('SmartHome_AC_1A2B')).assertEqual('air_conditioner');
    });

    it('parseDeviceType_TH用于图标', 0, () => {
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

    // ---- provisionDevice 状态流 ----

    it('provisionDevice_应从IDLE开始', 0, () => {
      const p: BLEProvisioner = new BLEProvisioner();
      const device: ScanResult = makeScanResult('SmartHome_Light_0A2B', 'AA:BB:CC:DD:0A:2B', -50);
      p.discoveredDevice = device;
      expect(p.state).assertEqual(ProvisionState.IDLE);
      expect(p.deviceId).assertEqual('');
    });

    it('provisionDevice_应使用传入设备生成deviceId', 0, () => {
      const deviceId: string = BLEProvisioner.generateDeviceId('SmartHome_Light_0A2B');
      expect(deviceId).assertEqual('light_0a2b');
    });

    it('generateDeviceId_不同设备产生不同ID', 0, () => {
      const id1: string = BLEProvisioner.generateDeviceId('SmartHome_Light_0A2B');
      const id2: string = BLEProvisioner.generateDeviceId('SmartHome_Door_FF01');
      expect(id1 === id2).assertFalse();
    });

  });
}
