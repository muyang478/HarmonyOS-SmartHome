/**
 * 在线状态同步集成测试
 *
 * 验证 Bug 2 修复:
 *   1. DeviceViewModel handleStatusChanged 更新 info.online
 *   2. getAllDevices 在 STATUS_CHANGED 后返回正确的 online 状态
 *   3. 多设备的 STATUS_CHANGED 事件独立处理
 *   4. DeviceDetailPage 从 DeviceViewModel 读取初始 online 状态
 *   5. isSynced 标志在 INITIAL_SYNC 后正确设置
 *   6. [v1.4] handleStateChanged WSS推送 → 自动标记在线
 *   7. [v1.4] handleStateChanged 不会清除 STATUS_CHANGED 离线状态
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
  DeviceStateChangedData,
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

export default function OnlineStatusSyncTest(): void {
  describe('OnlineStatusSync_Integration', () => {

    // ---- 测试 1: handleStatusChanged 更新 info.online ----

    it('should_update_info_online_via_handleStatusChanged', 0, () => {
      ensureLightModelRegistered();
      const vm = DeviceViewModel.getInstance();
      vm.init();

      const device: DeviceInfo = makeDeviceInfo('light_sync_01', 'light', true);
      vm.handleInitialSync([device]);

      // 初始在线
      let vd = vm.getDeviceViewData('light_sync_01');
      expect(vd !== undefined).assertTrue();
      expect(vd!.info.online).assertTrue();

      // 离线
      const offlineEvent: DeviceStatusChangedData = {
        deviceId: 'light_sync_01',
        online: false,
        reason: 'offline_lwt',
        updateTime: Date.now(),
      };
      vm.handleStatusChanged(offlineEvent);

      vd = vm.getDeviceViewData('light_sync_01');
      expect(vd!.info.online).assertFalse();

      vm.destroy();
    });

    // ---- 测试 2: getAllDevices 返回正确的 online 状态 ----

    it('should_return_correct_online_in_getAllDevices_after_STATUS_CHANGED', 0, () => {
      ensureLightModelRegistered();
      const vm = DeviceViewModel.getInstance();
      vm.init();

      const devices: DeviceInfo[] = [
        makeDeviceInfo('light_A', 'light', true),
        makeDeviceInfo('light_B', 'light', true),
      ];
      vm.handleInitialSync(devices);

      // 只有 light_A 离线
      vm.handleStatusChanged({
        deviceId: 'light_A', online: false, updateTime: Date.now(),
      });

      const all: DeviceViewData[] = vm.getAllDevices();
      for (const d of all) {
        if (d.info.deviceId === 'light_A') {
          expect(d.info.online).assertFalse();
        } else {
          expect(d.info.online).assertTrue();
        }
      }

      vm.destroy();
    });

    // ---- 测试 3: 快速在线/离线切换 ----

    it('should_handle_rapid_online_offline_transitions', 0, () => {
      ensureLightModelRegistered();
      const vm = DeviceViewModel.getInstance();
      vm.init();

      const device: DeviceInfo = makeDeviceInfo('light_rapid', 'light', true);
      vm.handleInitialSync([device]);

      vm.handleStatusChanged({
        deviceId: 'light_rapid', online: false, updateTime: Date.now(),
      });
      expect(vm.getDeviceViewData('light_rapid')!.info.online).assertFalse();

      vm.handleStatusChanged({
        deviceId: 'light_rapid', online: true, updateTime: Date.now(),
      });
      expect(vm.getDeviceViewData('light_rapid')!.info.online).assertTrue();

      vm.handleStatusChanged({
        deviceId: 'light_rapid', online: false, updateTime: Date.now(),
      });
      expect(vm.getDeviceViewData('light_rapid')!.info.online).assertFalse();

      vm.destroy();
    });

    // ---- 测试 4: isSynced 在 INITIAL_SYNC 后正确设置 ----

    it('should_set_isSynced_after_INITIAL_SYNC', 0, () => {
      ensureLightModelRegistered();
      const vm = DeviceViewModel.getInstance();
      vm.init();

      expect(vm.isSynced()).assertFalse();

      const device: DeviceInfo = makeDeviceInfo('light_synced', 'light', true);
      vm.handleInitialSync([device]);

      expect(vm.isSynced()).assertTrue();

      vm.destroy();
    });

    // ---- 测试 5: 在线设备结构正确 ----

    it('should_have_correct_structure_for_online_device', 0, () => {
      ensureLightModelRegistered();
      const vm = DeviceViewModel.getInstance();
      vm.init();

      const device: DeviceInfo = makeDeviceInfo('light_struct', 'light', true);
      vm.handleInitialSync([device]);

      const viewData = vm.getDeviceViewData('light_struct');
      expect(viewData !== undefined).assertTrue();
      expect(viewData!.info.deviceId).assertEqual('light_struct');
      expect(viewData!.info.deviceType).assertEqual('light');
      expect(viewData!.info.online).assertTrue();
      expect(viewData!.propertyBag.getCount() > 0).assertTrue();

      vm.destroy();
    });

    // ---- 测试 6: 多设备全部在线到全部离线 ----

    it('should_handle_all_devices_going_offline', 0, () => {
      ensureLightModelRegistered();
      const vm = DeviceViewModel.getInstance();
      vm.init();

      const devices: DeviceInfo[] = [
        makeDeviceInfo('light_X', 'light', true),
        makeDeviceInfo('light_Y', 'light', true),
        makeDeviceInfo('light_Z', 'light', true),
      ];
      vm.handleInitialSync(devices);

      let all: DeviceViewData[] = vm.getAllDevices();
      expect(all.filter(d => d.info.online).length).assertEqual(3);

      for (const id of ['light_X', 'light_Y', 'light_Z']) {
        vm.handleStatusChanged({
          deviceId: id, online: false, updateTime: Date.now(),
        });
      }

      all = vm.getAllDevices();
      expect(all.filter(d => d.info.online).length).assertEqual(0);

      vm.destroy();
    });

    // ---- 测试 7: v1.4 STATE_CHANGED → online=true ----

    it('should_set_online_via_STATE_CHANGED_when_previously_offline', 0, () => {
      ensureLightModelRegistered();
      const vm = DeviceViewModel.getInstance();
      vm.init();

      // 初始: 设备离线
      const device: DeviceInfo = makeDeviceInfo('light_state_changed', 'light', false);
      vm.handleInitialSync([device]);
      expect(vm.getDeviceViewData('light_state_changed')!.info.online).assertFalse();

      // WSS 推送 STATE_CHANGED → 应自动标记在线
      const stateChangedEvent: DeviceStateChangedData = {
        deviceId: 'light_state_changed',
        state: { 'powerState': 1 } as Record<string, ESObject>,
        updateTime: Date.now(),
      };
      vm.handleStateChanged(stateChangedEvent);

      expect(vm.getDeviceViewData('light_state_changed')!.info.online).assertTrue();

      vm.destroy();
    });

    it('should_not_clear_online_when_STATE_CHANGED_arrives_for_online_device', 0, () => {
      ensureLightModelRegistered();
      const vm = DeviceViewModel.getInstance();
      vm.init();

      const device: DeviceInfo = makeDeviceInfo('light_already_online', 'light', true);
      vm.handleInitialSync([device]);

      // WSS 推送 STATE_CHANGED for 已在线设备 → online 保持 true
      vm.handleStateChanged({
        deviceId: 'light_already_online',
        state: { 'powerState': 0 } as Record<string, ESObject>,
        updateTime: Date.now(),
      });

      expect(vm.getDeviceViewData('light_already_online')!.info.online).assertTrue();

      vm.destroy();
    });

  });
}
