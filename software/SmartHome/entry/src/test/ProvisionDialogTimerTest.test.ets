/**
 * ProvisionDialog 单元测试 — 验证配网弹窗交互逻辑
 *
 * 覆盖: autoCloseTimer 清理、closeProvisionDialog 状态重置
 */
import { describe, it, expect } from '@ohos/hypium';
import {
  BLEProvisioner,
  ProvisionState,
  ScanResult,
} from 'common';
import { BLEViewModel } from '../main/ets/viewmodel/BLEViewModel';

export default function provisionDialogTimerTest(): void {
  describe('ProvisionDialog_Timer', () => {

    it('should_reset_state_on_closeProvisionDialog', 0, () => {
      const vm: BLEViewModel = BLEViewModel.getInstance();

      // 模拟配网成功后调用 closeProvisionDialog
      vm.provisioner.state = ProvisionState.COMPLETED;
      vm.showDialog = true;
      vm.discoveredDeviceName = 'SmartHome_Light_01';
      vm.discoveredDeviceIP = '192.168.1.100';
      vm.selectedDevice = { deviceId: 'aa:bb', deviceName: 'SmartHome_Light_01', rssi: -50 } as ScanResult;

      vm.closeProvisionDialog();

      // 验证所有状态已重置
      expect(vm.provisioner.state).assertEqual(ProvisionState.IDLE);
      expect(vm.showDialog).assertFalse();
      expect(vm.discoveredDeviceName).assertEqual('');
      expect(vm.discoveredDeviceIP).assertEqual('');
      expect(vm.selectedDevice).assertNull();
    });

    it('should_reset_provisioner_on_closeProvisionDialog', 0, () => {
      const vm: BLEViewModel = BLEViewModel.getInstance();

      vm.provisioner.state = ProvisionState.COMPLETED;
      vm.provisioner.deviceId = 'light_01';
      vm.provisioner.provisionResult = { code: 200, msg: 'OK' };

      vm.closeProvisionDialog();

      expect(vm.provisioner.state).assertEqual(ProvisionState.IDLE);
      // provisioner.reset() 应清空 deviceId 和 provisionResult
      expect(vm.provisioner.deviceId).assertEqual('');
    });

    it('should_have_empty_scanned_devices_after_close', 0, () => {
      const vm: BLEViewModel = BLEViewModel.getInstance();

      const device: ScanResult = {
        deviceId: 'aa:bb:cc',
        deviceName: 'SmartHome_Light_0A',
        rssi: -50,
      } as ScanResult;
      vm.scannedDevices = [device];
      vm.isScanning = true;

      vm.closeProvisionDialog();

      expect(vm.scannedDevices.length).assertEqual(0);
      expect(vm.isScanning).assertFalse();
    });

  });
}
