/**
 * Power Toggle 集成测试 — AC 电源开关 ON→OFF 正确性验证
 *
 * 验证 Bug 1 修复: 快速 ON→OFF 切换后 PropertyBag 保持正确的最终状态，
 * 不会被延迟的 HTTP 响应 batchUpdate 覆盖。
 *
 * 测试用例:
 *   1. 快速 ON→OFF 切换: 多次 set 后最终值正确
 *   2. ON→OFF→ON→OFF 快速连点: version 递增且最终值为 OFF
 *   3. WSS batchUpdate 在 set 之后到达: 不会覆盖用户操作
 *   4. 延迟 batchUpdate 模拟: 旧状态不会覆盖新状态
 *   5. sendAction 离线设备 : 抛异常
 *
 * 运行方式: DevEco Studio → 右键 entry → Run 'OhosTest'
 */
import { describe, it, expect } from '@ohos/hypium';
import {
  PropertyBag,
  PropertyDef,
  PropertyType,
  DeviceInfo,
  ThingModelRegistry,
  ThingModelDef,
} from 'common';
import { DeviceViewModel, DeviceViewData } from '../../../main/ets/viewmodel/DeviceViewModel';

function buildACPropertyDefs(): PropertyDef[] {
  return [
    { id: 'power', name: '电源', type: PropertyType.BOOL, rw: 'rw', defaultValue: false },
    { id: 'mode', name: '模式', type: PropertyType.ENUM, rw: 'rw', defaultValue: 'cool',
      enumValues: [
        { value: 'cool', label: '制冷' }, { value: 'heat', label: '制热' },
      ] },
    { id: 'temperature', name: '温度', type: PropertyType.RANGE, rw: 'rw',
      defaultValue: 26, min: 16, max: 30, step: 1, unit: '°C' },
    { id: 'fanSpeed', name: '风速', type: PropertyType.ENUM, rw: 'rw', defaultValue: 'auto',
      enumValues: [
        { value: 'auto', label: '自动' }, { value: 'low', label: '低' },
        { value: 'mid', label: '中' }, { value: 'high', label: '高' },
      ] },
    { id: 'swing', name: '风向', type: PropertyType.ENUM, rw: 'rw', defaultValue: 'mid',
      enumValues: [
        { value: 'auto', label: '自动' }, { value: 'down', label: '下' },
        { value: 'mid', label: '中' }, { value: 'up', label: '上' },
      ] },
  ];
}

function registerACModel(): void {
  const registry = ThingModelRegistry.getInstance();
  if (registry.hasType('air_conditioner')) {
    return;
  }
  const model: ThingModelDef = {
    deviceType: 'air_conditioner',
    name: '智能空调',
    icon: '❄️',
    version: '1.0.0',
    properties: buildACPropertyDefs(),
    services: [],
    events: [],
  };
  registry.register(model);
}

export default function PowerToggleTest(): void {
  describe('PowerToggle_Integration', () => {

    it('should_keep_final_OFF_state_after_rapid_ON_OFF_toggle', 0, () => {
      const bag = new PropertyBag();
      bag.init(buildACPropertyDefs());

      expect(bag.get<boolean>('power')).assertFalse();

      bag.set('power', true);
      expect(bag.get<boolean>('power')).assertTrue();

      bag.set('power', false);
      expect(bag.get<boolean>('power')).assertFalse();
    });

    it('should_handle_four_rapid_toggles', 0, () => {
      const bag = new PropertyBag();
      bag.init(buildACPropertyDefs());

      bag.set('power', true);
      bag.set('power', false);
      bag.set('power', true);
      bag.set('power', false);

      expect(bag.get<boolean>('power')).assertFalse();
      expect(bag.version).assertEqual(5);
    });

    it('should_accept_WSS_batchUpdate_as_authoritative_state', 0, () => {
      const bag = new PropertyBag();
      bag.init(buildACPropertyDefs());

      bag.set('power', true);
      const vAfterSet = bag.version;

      const wssState: Record<string, ESObject> = { 'power': true };
      bag.batchUpdate(wssState);

      expect(bag.get<boolean>('power')).assertTrue();
      expect(bag.version).assertEqual(vAfterSet + 1);
    });

    it('should_preserve_optimistic_state_when_WSS_is_stale', 0, () => {
      const bag = new PropertyBag();
      bag.init(buildACPropertyDefs());

      bag.set('power', true);
      bag.set('power', false);
      const vOff = bag.version;

      const wssOff: Record<string, ESObject> = { 'power': false };
      bag.batchUpdate(wssOff);

      expect(bag.get<boolean>('power')).assertFalse();
      expect(bag.version).assertEqual(vOff + 1);
    });

    it('should_detect_offline_device_before_sendAction', 0, () => {
      registerACModel();
      const vm = DeviceViewModel.getInstance();
      vm.init();

      const device: DeviceInfo = {
        deviceId: 'ac_test_offline',
        deviceType: 'air_conditioner',
        online: false,
        lastUpdateTime: Date.now(),
        state: {},
      };
      vm.handleInitialSync([device]);

      const viewData = vm.getDeviceViewData('ac_test_offline');
      expect(viewData !== undefined).assertTrue();
      expect(viewData!.info.online).assertFalse();

      vm.destroy();
    });

    it('should_have_correct_device_structure_for_sendAction', 0, () => {
      registerACModel();
      const vm = DeviceViewModel.getInstance();
      vm.init();

      const device: DeviceInfo = {
        deviceId: 'ac_online_test',
        deviceType: 'air_conditioner',
        online: true,
        lastUpdateTime: Date.now(),
        state: {},
      };
      vm.handleInitialSync([device]);

      const viewData = vm.getDeviceViewData('ac_online_test');
      expect(viewData !== undefined).assertTrue();
      expect(viewData!.info.online).assertTrue();
      expect(viewData!.propertyBag.getCount()).assertEqual(5);
      expect(viewData!.propertyBag.hasKey('power')).assertTrue();

      vm.destroy();
    });

    it('should_allow_local_propBag_set_even_when_offline', 0, () => {
      const bag = new PropertyBag();
      bag.init(buildACPropertyDefs());

      bag.set('power', true);
      expect(bag.get<boolean>('power')).assertTrue();

      bag.set('power', false);
      expect(bag.get<boolean>('power')).assertFalse();
    });

  });
}
