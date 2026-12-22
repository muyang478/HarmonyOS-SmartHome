/**
 * BLEViewModel 单元测试
 *
 * 验证 BLE 配网 ViewModel 的纯逻辑部分:
 *   1. selectDevice — 选中设备状态管理
 *   2. startDeviceScan — 扫描状态管理
 *   3. validateCredential / isCredentialValid — 凭证校验委托
 *   4. resetAll / cancelProvision — 状态重置
 *   5. closeProvisionDialog — 关闭弹窗不清除 WiFi SSID
 *   6. ProvisionHelper 新方法: formatRSSI
 *
 * 注: 依赖 @ohos.bluetooth / HUKS / UserPreferenceStore 的平台调用不在此测试。
 *
 * 运行方式: DevEco Studio → 右键 entry → Run 'EntryTest'
 */
import { describe, it, expect } from '@ohos/hypium';
import {
  ProvisionHelper,
  ScanResult,
} from 'common';
import { BLEViewModel } from '../main/ets/viewmodel/BLEViewModel';

function makeScanResult(name: string, id: string, rssi: number): ScanResult {
  return {
    deviceId: id,
    deviceName: name,
    rssi: rssi,
    macAddress: 'AABB',
  };
}

export default function BLEViewModelTest(): void {
  describe('BLEViewModel', () => {

    it('新实例应处于初始状态', 0, () => {
      const vm: BLEViewModel = BLEViewModel.getInstance();
      vm.resetAll();
      expect(vm.scannedDevices.length).assertEqual(0);
      expect(vm.isScanning).assertFalse();
      expect(vm.selectedDevice === null).assertTrue();
      expect(vm.wifiSSID).assertEqual('');
      expect(vm.wifiPassword).assertEqual('');
    });

    // ---- selectDevice ----

    it('selectDevice_应保存选中设备', 0, () => {
      const vm: BLEViewModel = BLEViewModel.getInstance();
      const device: ScanResult = makeScanResult('SmartHome_Light_0A2B', 'AA:BB:CC:DD:0A:2B', -50);
      vm.selectDevice(device);
      expect(vm.selectedDevice!.deviceName).assertEqual('SmartHome_Light_0A2B');
      expect(vm.selectedDevice!.deviceId).assertEqual('AA:BB:CC:DD:0A:2B');
      expect(vm.selectedDevice!.rssi).assertEqual(-50);
    });

    it('selectDevice_覆盖之前的选择', 0, () => {
      const vm: BLEViewModel = BLEViewModel.getInstance();
      const device1: ScanResult = makeScanResult('SmartHome_Light_0A2B', 'id1', -50);
      const device2: ScanResult = makeScanResult('SmartHome_Door_FF01', 'id2', -60);
      vm.selectDevice(device1);
      vm.selectDevice(device2);
      expect(vm.selectedDevice!.deviceName).assertEqual('SmartHome_Door_FF01');
    });

    it('selectDevice_不改变其他状态', 0, () => {
      const vm: BLEViewModel = BLEViewModel.getInstance();
      vm.wifiSSID = 'MyWiFi';
      vm.wifiPassword = 'test1234';
      const device: ScanResult = makeScanResult('SmartHome_Light_0A2B', 'id1', -50);
      vm.selectDevice(device);
      expect(vm.wifiSSID).assertEqual('MyWiFi');
      expect(vm.wifiPassword).assertEqual('test1234');
    });

    // ---- 凭证校验 ----

    it('validateCredential_空凭据应不通过', 0, () => {
      const vm: BLEViewModel = BLEViewModel.getInstance();
      vm.resetAll();
      expect(vm.isCredentialValid()).assertFalse();
    });

    it('validateCredential_有效凭据应通过', 0, () => {
      const vm: BLEViewModel = BLEViewModel.getInstance();
      vm.wifiSSID = 'MyWiFi';
      vm.wifiPassword = 'test1234';
      expect(vm.isCredentialValid()).assertTrue();
    });

    it('validateCredential_短密码应不通过', 0, () => {
      const vm: BLEViewModel = BLEViewModel.getInstance();
      vm.wifiSSID = 'MyWiFi';
      vm.wifiPassword = '123';
      expect(vm.isCredentialValid()).assertFalse();
    });

    // ---- 状态重置 ----

    it('resetAll_应清除所有WiFi与设备状态', 0, () => {
      const vm: BLEViewModel = BLEViewModel.getInstance();
      vm.wifiSSID = 'MyWiFi';
      vm.wifiPassword = 'test1234';
      const device: ScanResult = makeScanResult('SmartHome_Light_0A2B', 'id1', -50);
      vm.selectDevice(device);
      vm.aesKeyBase64 = 'Zm9vYmFy';
      vm.keyAlias = 'iot_key_1';
      vm.resetAll();
      expect(vm.wifiSSID).assertEqual('');
      expect(vm.wifiPassword).assertEqual('');
      expect(vm.selectedDevice === null).assertTrue();
      expect(vm.aesKeyBase64).assertEqual('');
      expect(vm.keyAlias).assertEqual('');
    });

    it('resetAll_应清空设备列表', 0, () => {
      const vm: BLEViewModel = BLEViewModel.getInstance();
      vm.scannedDevices = [makeScanResult('SmartHome_Light_0A2B', 'id1', -50)];
      vm.isScanning = true;
      vm.scanError = 'some error';
      vm.resetAll();
      expect(vm.scannedDevices.length).assertEqual(0);
      expect(vm.isScanning).assertFalse();
      expect(vm.scanError).assertEqual('');
    });

    it('cancelProvision_应重置配网但不清除WiFi凭据', 0, () => {
      const vm: BLEViewModel = BLEViewModel.getInstance();
      vm.wifiSSID = 'MyWiFi';
      vm.wifiPassword = 'test1234';
      vm.cancelProvision();
      // cancelProvision 不清除 WiFi 凭据（保留供下次使用）
      expect(vm.wifiSSID).assertEqual('MyWiFi');
      expect(vm.wifiPassword).assertEqual('test1234');
      expect(vm.selectedDevice === null).assertTrue();
      expect(vm.isScanning).assertFalse();
    });

    it('closeProvisionDialog_应清除选中设备但保留WiFi凭据', 0, () => {
      const vm: BLEViewModel = BLEViewModel.getInstance();
      vm.wifiSSID = 'MyWiFi';
      vm.wifiPassword = 'test1234';
      const device: ScanResult = makeScanResult('SmartHome_Light_0A2B', 'id1', -50);
      vm.selectDevice(device);
      vm.closeProvisionDialog();
      expect(vm.wifiSSID).assertEqual('MyWiFi');
      expect(vm.selectedDevice === null).assertTrue();
      expect(vm.showDialog).assertFalse();
    });

  });

  describe('ProvisionHelper.formatRSSI', () => {

    it('formatRSSI_-40应返回强', 0, () => {
      expect(ProvisionHelper.formatRSSI(-40)).assertEqual('强');
    });

    it('formatRSSI_-55应返回良好', 0, () => {
      expect(ProvisionHelper.formatRSSI(-55)).assertEqual('良好');
    });

    it('formatRSSI_-70应返回一般', 0, () => {
      expect(ProvisionHelper.formatRSSI(-70)).assertEqual('一般');
    });

    it('formatRSSI_-80应返回弱', 0, () => {
      expect(ProvisionHelper.formatRSSI(-80)).assertEqual('弱');
    });

    it('formatRSSI_-95应返回极弱', 0, () => {
      expect(ProvisionHelper.formatRSSI(-95)).assertEqual('极弱');
    });

  });
}
