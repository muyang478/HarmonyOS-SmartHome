/**
 * DeviceCard 在线状态集成测试 — 设备卡片在线/离线状态正确反映
 *
 * 验证 Bug 2 修复: DeviceViewModel 更新 online 状态后，
 * getAllDevices() 返回正确的状态快照，Index.refreshDeviceList 能正确同步。
 *
 * 测试用例:
 *   1. STATUS_CHANGED 事件后 getAllDevices 反映正确 online
 *   2. 快速 online→offline→online 切换
 *   3. 只有指定设备的状态变更，其他设备不受影响
 *   4. DeviceViewData snapshot 的 online 与 VM 内部状态一致
 *
 * 运行方式: DevEco Studio → 右键 entry → Run 'OhosTest'
 */
import { describe, it, expect } from '@ohos/hypium';
import {
  DeviceInfo,
  PropertyBag,
  ThingModelRegistry,
  ThingModelDef,
  PropertyDef,
  PropertyType,
  DeviceStatusChangedData,
} from 'common';
import { DeviceViewModel, DeviceViewData } from '../../../main/ets/viewmodel/DeviceViewModel';

function makeDeviceInfo(deviceId: string, deviceType: string, online: boolean): DeviceInfo {
  return {
    deviceId: deviceId,
    deviceType: deviceType,
    online: online,
    lastUpdateTime: Date.now(),
    state: {},
  };
}

function ensureLightModelRegistered(): void {
  const registry = ThingModelRegistry.getInstance();
  if (registry.hasType('light')) {
    return;
  }
  const powerState: PropertyDef = {
    id: 'powerState', name: '开关', type: PropertyType.BOOL, rw: 'rw', defaultValue: false,
  };
  const model: ThingModelDef = {
    deviceType: 'light',
    name: '智能灯',
    icon: '💡',
    version: '1.0.0',
    properties: [powerState],
    services: [],
    events: [],
  };
  registry.register(model);
}

export default function DeviceCardStatusTest(): void {
  describe('DeviceCardStatus_Integration', () => {

    // ---- 测试 1: STATUS_CHANGED 后 getAllDevices 反映正确状态 ----

    it('should_reflect_online_status_in_getAllDevices_after_STATUS_CHANGED', 0, () => {
      ensureLightModelRegistered();
      const vm = DeviceViewModel.getInstance();
      vm.init();

      const device: DeviceInfo = makeDeviceInfo('light_card_01', 'light', true);
      vm.handleInitialSync([device]);

      // 初始在线
      let all: DeviceViewData[] = vm.getAllDevices();
      expect(all.length).assertEqual(1);
      expect(all[0].info.online).assertTrue();

      // 设备离线
      vm.handleStatusChanged({
        deviceId: 'light_card_01',
        online: false,
        reason: 'offline_lwt',
        updateTime: Date.now(),
      });

      all = vm.getAllDevices();
      expect(all[0].info.online).assertFalse();

      vm.destroy();
    });

    // ---- 测试 2: 快速 online→offline→online 切换 ----

    it('should_handle_rapid_online_offline_online_transitions', 0, () => {
      ensureLightModelRegistered();
      const vm = DeviceViewModel.getInstance();
      vm.init();

      const device: DeviceInfo = makeDeviceInfo('light_card_02', 'light', true);
      vm.handleInitialSync([device]);

      // 离线
      vm.handleStatusChanged({
        deviceId: 'light_card_02', online: false, updateTime: Date.now(),
      });
      expect(vm.getAllDevices()[0].info.online).assertFalse();

      // 上线
      vm.handleStatusChanged({
        deviceId: 'light_card_02', online: true, updateTime: Date.now(),
      });
      expect(vm.getAllDevices()[0].info.online).assertTrue();

      // 再次离线
      vm.handleStatusChanged({
        deviceId: 'light_card_02', online: false, updateTime: Date.now(),
      });
      expect(vm.getAllDevices()[0].info.online).assertFalse();

      vm.destroy();
    });

    // ---- 测试 3: 只有指定设备的状态变更 ----

    it('should_only_update_target_device_online_status', 0, () => {
      ensureLightModelRegistered();
      const vm = DeviceViewModel.getInstance();
      vm.init();

      const devices: DeviceInfo[] = [
        makeDeviceInfo('light_A', 'light', true),
        makeDeviceInfo('light_B', 'light', true),
        makeDeviceInfo('light_C', 'light', true),
      ];
      vm.handleInitialSync(devices);

      // 只有 light_B 离线
      vm.handleStatusChanged({
        deviceId: 'light_B', online: false, updateTime: Date.now(),
      });

      const all: DeviceViewData[] = vm.getAllDevices();
      for (const d of all) {
        if (d.info.deviceId === 'light_B') {
          expect(d.info.online).assertFalse();
        } else {
          expect(d.info.online).assertTrue();
        }
      }

      vm.destroy();
    });

    // ---- 测试 4: getAllDevices 快照与内部状态一致 ----

    it('should_have_consistent_online_status_between_snapshot_and_internal', 0, () => {
      ensureLightModelRegistered();
      const vm = DeviceViewModel.getInstance();
      vm.init();

      const devices: DeviceInfo[] = [
        makeDeviceInfo('light_snap_01', 'light', true),
        makeDeviceInfo('light_snap_02', 'light', false),
      ];
      vm.handleInitialSync(devices);

      // getAllDevices 快照
      const all: DeviceViewData[] = vm.getAllDevices();
      let onlineCount = 0;
      let offlineCount = 0;
      for (const d of all) {
        if (d.info.online) {
          onlineCount++;
        } else {
          offlineCount++;
        }
      }
      expect(onlineCount).assertEqual(1);
      expect(offlineCount).assertEqual(1);

      // 把 light_snap_01 标记为离线
      vm.handleStatusChanged({
        deviceId: 'light_snap_01', online: false, updateTime: Date.now(),
      });

      const all2: DeviceViewData[] = vm.getAllDevices();
      onlineCount = 0;
      offlineCount = 0;
      for (const d of all2) {
        if (d.info.online) {
          onlineCount++;
        } else {
          offlineCount++;
        }
      }
      expect(onlineCount).assertEqual(0);
      expect(offlineCount).assertEqual(2);

      vm.destroy();
    });

    // ---- 测试 5: 设备详情页订阅 STATUS_CHANGED 验证 ----

    it('should_update_DeviceViewData_online_field_directly', 0, () => {
      ensureLightModelRegistered();
      const vm = DeviceViewModel.getInstance();
      vm.init();

      const device: DeviceInfo = makeDeviceInfo('light_direct', 'light', true);
      vm.handleInitialSync([device]);

      // getDeviceViewData 直接读取
      const view1 = vm.getDeviceViewData('light_direct');
      expect(view1 !== undefined).assertTrue();
      expect(view1!.info.online).assertTrue();

      vm.handleStatusChanged({
        deviceId: 'light_direct', online: false, updateTime: Date.now(),
      });

      const view2 = vm.getDeviceViewData('light_direct');
      expect(view2 !== undefined).assertTrue();
      expect(view2!.info.online).assertFalse();

      vm.destroy();
    });

  });
}
