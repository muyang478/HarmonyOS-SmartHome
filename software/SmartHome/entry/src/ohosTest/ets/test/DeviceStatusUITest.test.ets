/**
 * 设备状态 UI 更新集成测试
 *
 * 验证设备在线/离线状态变更时 UI 层能正确反映:
 *   1. STATUS_CHANGED 事件 → DeviceViewModel 更新 info.online
 *   2. DeviceViewModel handleStatusChanged 正确同步在线状态
 *   3. DeviceViewModel handleInitialSync 为已知/未知设备正确初始化
 *   4. isDeleted() 阻止已删除设备重新出现
 *   5. DeviceViewData 快照的 online 字段正确反映当前状态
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
  DeviceRepository,
} from 'common';
import { DeviceViewModel, DeviceViewData } from '../../../main/ets/viewmodel/DeviceViewModel';

/**
 * 测试辅助：创建最小 DeviceInfo 对象
 */
function makeDeviceInfo(deviceId: string, deviceType: string, online: boolean): DeviceInfo {
  return {
    deviceId: deviceId,
    deviceType: deviceType,
    online: online,
    lastUpdateTime: Date.now(),
    state: {},
  };
}

/**
 * 注册 light 物模型到注册中心
 */
function ensureLightModelRegistered(): void {
  const registry: ThingModelRegistry = ThingModelRegistry.getInstance();
  if (registry.hasType('light')) {
    return;
  }

  const powerState: PropertyDef = {
    id: 'powerState',
    name: '开关',
    type: PropertyType.BOOL,
    rw: 'rw',
    defaultValue: false,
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

export default function DeviceStatusUITest(): void {
  describe('DeviceStatusUI_Integration', () => {

    // ---- 测试 1: INITIAL_SYNC 后在线状态正确 ----

    it('should_have_correct_online_status_after_INITIAL_SYNC', 0, () => {
      ensureLightModelRegistered();
      const vm: DeviceViewModel = DeviceViewModel.getInstance();
      vm.init();

      const deviceA: DeviceInfo = makeDeviceInfo('light_01', 'light', true);
      const deviceB: DeviceInfo = makeDeviceInfo('light_02', 'light', false);

      vm.handleInitialSync([deviceA, deviceB]);

      const all: DeviceViewData[] = vm.getAllDevices();
      expect(all.length).assertEqual(2);

      // light_01 在线
      const viewA: DeviceViewData | undefined = all.find(
        (d: DeviceViewData) => d.info.deviceId === 'light_01'
      );
      expect(viewA !== undefined).assertTrue();
      expect(viewA!.info.online).assertTrue();

      // light_02 离线
      const viewB: DeviceViewData | undefined = all.find(
        (d: DeviceViewData) => d.info.deviceId === 'light_02'
      );
      expect(viewB !== undefined).assertTrue();
      expect(viewB!.info.online).assertFalse();

      vm.destroy();
    });

    // ---- 测试 2: STATUS_CHANGED 设备上线 → 离线 ----

    it('should_transition_online_to_offline_on_STATUS_CHANGED', 0, () => {
      ensureLightModelRegistered();
      const vm: DeviceViewModel = DeviceViewModel.getInstance();
      vm.init();

      const device: DeviceInfo = makeDeviceInfo('light_01', 'light', true);
      vm.handleInitialSync([device]);

      // 初始在线
      let view: DeviceViewData | undefined = vm.getAllDevices().find(
        (d: DeviceViewData) => d.info.deviceId === 'light_01'
      );
      expect(view!.info.online).assertTrue();

      // 设备离线
      const offlineEvent: DeviceStatusChangedData = {
        deviceId: 'light_01',
        online: false,
        reason: 'offline_lwt',
        updateTime: Date.now(),
      };
      vm.handleStatusChanged(offlineEvent);

      view = vm.getAllDevices().find(
        (d: DeviceViewData) => d.info.deviceId === 'light_01'
      );
      expect(view!.info.online).assertFalse();

      vm.destroy();
    });

    // ---- 测试 3: STATUS_CHANGED 设备离线 → 上线 ----

    it('should_transition_offline_to_online_on_STATUS_CHANGED', 0, () => {
      ensureLightModelRegistered();
      const vm: DeviceViewModel = DeviceViewModel.getInstance();
      vm.init();

      const device: DeviceInfo = makeDeviceInfo('light_01', 'light', false);
      vm.handleInitialSync([device]);

      let view: DeviceViewData | undefined = vm.getAllDevices().find(
        (d: DeviceViewData) => d.info.deviceId === 'light_01'
      );
      expect(view!.info.online).assertFalse();

      // 设备上线
      const onlineEvent: DeviceStatusChangedData = {
        deviceId: 'light_01',
        online: true,
        reason: '',
        updateTime: Date.now(),
      };
      vm.handleStatusChanged(onlineEvent);

      view = vm.getAllDevices().find(
        (d: DeviceViewData) => d.info.deviceId === 'light_01'
      );
      expect(view!.info.online).assertTrue();

      vm.destroy();
    });

    // ---- 测试 4: DeviceViewData 快照反映在线状态 ----

    it('should_reflect_online_status_in_DeviceViewData_snapshot', 0, () => {
      ensureLightModelRegistered();
      const vm: DeviceViewModel = DeviceViewModel.getInstance();
      vm.init();

      const onlineDevice: DeviceInfo = makeDeviceInfo('light_online', 'light', true);
      const offlineDevice: DeviceInfo = makeDeviceInfo('light_offline', 'light', false);
      vm.handleInitialSync([onlineDevice, offlineDevice]);

      // getAllDevices() 返回快照，验证每个 ViewData 的 info.online
      const all: DeviceViewData[] = vm.getAllDevices();

      let onlineCount: number = 0;
      let offlineCount: number = 0;
      for (const d of all) {
        if (d.info.online) {
          onlineCount++;
        } else {
          offlineCount++;
        }
      }
      expect(onlineCount).assertEqual(1);
      expect(offlineCount).assertEqual(1);

      vm.destroy();
    });

    // ---- 测试 5: 频繁上线/离线状态切换 ----

    it('should_handle_rapid_online_offline_toggle', 0, () => {
      ensureLightModelRegistered();
      const vm: DeviceViewModel = DeviceViewModel.getInstance();
      vm.init();

      const device: DeviceInfo = makeDeviceInfo('light_01', 'light', true);
      vm.handleInitialSync([device]);

      // 离线
      vm.handleStatusChanged({
        deviceId: 'light_01',
        online: false,
        reason: 'offline_lwt',
        updateTime: Date.now(),
      });
      expect(vm.getAllDevices().find(
        (d: DeviceViewData) => d.info.deviceId === 'light_01'
      )!.info.online).assertFalse();

      // 上线
      vm.handleStatusChanged({
        deviceId: 'light_01',
        online: true,
        reason: '',
        updateTime: Date.now(),
      });
      expect(vm.getAllDevices().find(
        (d: DeviceViewData) => d.info.deviceId === 'light_01'
      )!.info.online).assertTrue();

      // 再次离线
      vm.handleStatusChanged({
        deviceId: 'light_01',
        online: false,
        reason: 'offline_lwt',
        updateTime: Date.now(),
      });
      expect(vm.getAllDevices().find(
        (d: DeviceViewData) => d.info.deviceId === 'light_01'
      )!.info.online).assertFalse();

      vm.destroy();
    });

    // ---- 测试 6: isDeleted() 阻止已删除设备在 STATUS_CHANGED 中自动重建 ----

    it('should_not_auto_create_deleted_device_on_STATUS_CHANGED', 0, async (done: () => void) => {
      ensureLightModelRegistered();
      const vm: DeviceViewModel = DeviceViewModel.getInstance();
      vm.init();

      const repo: DeviceRepository = DeviceRepository.getInstance();
      await repo.clear();

      // 模拟设备已被用户删除 → isDeleted() = true
      await repo.ensureEntry('deleted_light', 'light');
      await repo.remove('deleted_light');
      expect(repo.isDeleted('deleted_light')).assertTrue();

      // 发送 STATUS_CHANGED 事件
      const event: DeviceStatusChangedData = {
        deviceId: 'deleted_light',
        online: true,
        reason: '',
        updateTime: Date.now(),
      };
      vm.handleStatusChanged(event);

      // 已删除设备不应被自动创建
      expect(vm.hasDevice('deleted_light')).assertFalse();

      vm.destroy();
      done();
    });

    // ---- 测试 7: 未知设备在 STATE_CHANGED 中自动创建（非已删除设备） ----

    it('should_auto_create_unknown_device_on_STATE_CHANGED', 0, () => {
      ensureLightModelRegistered();
      const vm: DeviceViewModel = DeviceViewModel.getInstance();
      vm.init();

      const device: DeviceInfo = makeDeviceInfo('light_01', 'light', true);
      vm.handleInitialSync([device]);

      // 发一个未知设备的状态变更
      const stateData: Record<string, ESObject> = { 'powerState': true };
      const stateEvent: DeviceStateChangedData = {
        deviceId: 'new_light_02',
        state: stateData,
        updateTime: Date.now(),
      };
      vm.handleStateChanged(stateEvent);

      // 应自动创建条目
      expect(vm.hasDevice('new_light_02')).assertTrue();
      expect(vm.getDeviceCount()).assertEqual(2);

      vm.destroy();
    });

    // ---- 测试 8: 多设备同时离线 ----

    it('should_handle_multiple_devices_offline', 0, () => {
      ensureLightModelRegistered();
      const vm: DeviceViewModel = DeviceViewModel.getInstance();
      vm.init();

      const devices: DeviceInfo[] = [
        makeDeviceInfo('light_01', 'light', true),
        makeDeviceInfo('light_02', 'light', true),
        makeDeviceInfo('light_03', 'light', true),
      ];
      vm.handleInitialSync(devices);

      // 全部在线
      expect(vm.getAllDevices().filter((d: DeviceViewData) => d.info.online).length).assertEqual(3);

      // 全部离线
      for (const id of ['light_01', 'light_02', 'light_03']) {
        vm.handleStatusChanged({
          deviceId: id,
          online: false,
          reason: 'offline_lwt',
          updateTime: Date.now(),
        });
      }

      const allOffline: DeviceViewData[] = vm.getAllDevices();
      for (const d of allOffline) {
        expect(d.info.online).assertFalse();
      }

      vm.destroy();
    });

    // ---- 测试 9: getDeviceViewData 返回正确的 online 状态 ----

    it('should_return_correct_online_status_via_getDeviceViewData', 0, () => {
      ensureLightModelRegistered();
      const vm: DeviceViewModel = DeviceViewModel.getInstance();
      vm.init();

      const device: DeviceInfo = makeDeviceInfo('light_01', 'light', true);
      vm.handleInitialSync([device]);

      const viewData: DeviceViewData | undefined = vm.getDeviceViewData('light_01');
      expect(viewData !== undefined).assertTrue();
      expect(viewData!.info.online).assertTrue();

      // 离线
      vm.handleStatusChanged({
        deviceId: 'light_01',
        online: false,
        reason: 'offline_lwt',
        updateTime: Date.now(),
      });

      const viewDataOffline: DeviceViewData | undefined = vm.getDeviceViewData('light_01');
      expect(viewDataOffline !== undefined).assertTrue();
      expect(viewDataOffline!.info.online).assertFalse();

      vm.destroy();
    });

  });
}
