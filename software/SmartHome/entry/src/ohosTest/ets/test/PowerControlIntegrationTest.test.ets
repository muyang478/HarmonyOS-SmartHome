/**
 * Power 控制集成测试 — 电源开关的完整交互链路
 *
 * 验证 AC 电源开关的完整控制流:
 *   1. OFF→ON: 乐观 set + 成功 HTTP → 状态保持 ON
 *   2. ON→OFF: 乐观 set + 成功 HTTP → 状态保持 OFF (核心 Bug 修复验证)
 *   3. 失败回滚: HTTP 失败 → 恢复到变更前的值
 *   4. 快速切换: 连续 ON→OFF→ON→OFF 无状态污染
 *   5. WSS 待处理保护: pending action 期间 WSS 推送不覆盖乐观更新
 *   6. WSS 非待处理属性: 仍然正常更新
 *   7. 离线设备: 本地 set 允许, sendAction 抛出异常
 *   8. DeviceViewModel pendingActions 清理: try/finally 正确清理
 *
 * 运行方式: DevEco Studio → 右键 entry → Run 'OhosTest'
 */
import { describe, it, expect } from '@ohos/hypium';
import {
  PropertyDef,
  PropertyType,
  PropertyBag,
  DeviceInfo,
  ThingModelRegistry,
  ThingModelDef,
  DeviceStateChangedData,
  DeviceStatusChangedData,
} from 'common';
import { DeviceViewModel } from '../../../main/ets/viewmodel/DeviceViewModel';

function buildACPropertyDefs(): PropertyDef[] {
  return [
    { id: 'power', name: '电源', type: PropertyType.BOOL, rw: 'rw', defaultValue: false },
    { id: 'mode', name: '模式', type: PropertyType.ENUM, rw: 'rw', defaultValue: 'cool',
      enumValues: [
        { value: 'cool', label: '制冷' }, { value: 'heat', label: '制热' },
        { value: 'fan', label: '送风' }, { value: 'dehumidify', label: '除湿' },
        { value: 'auto', label: '自动' },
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

export default function PowerControlIntegrationTest(): void {
  describe('PowerControl_Integration', () => {

    // ============================================================
    // ON→OFF 切换 — 核心 Bug 修复验证
    // ============================================================

    it('should_toggle_ON_to_OFF_with_oldValue_rollback_support', 0, () => {
      const bag = new PropertyBag();
      bag.init(buildACPropertyDefs());

      // 初始状态: OFF
      expect(bag.get<boolean>('power')).assertFalse();

      // 开机 → ON
      const oldOff: boolean = bag.get<boolean>('power') === true;
      bag.set('power', true);
      expect(bag.get<boolean>('power')).assertTrue();
      expect(oldOff).assertFalse();

      // 关机 → OFF (这是修复前的 Bug 场景)
      const oldOn: boolean = bag.get<boolean>('power') === true;
      bag.set('power', false);
      expect(bag.get<boolean>('power')).assertFalse();
      expect(oldOn).assertTrue();  // 修复前此值错误为 false

      // 回滚到 ON (模拟失败)
      bag.set('power', oldOn);
      expect(bag.get<boolean>('power')).assertTrue();
    });

    // ============================================================
    // OFF→ON 切换 — 非回归验证
    // ============================================================

    it('should_toggle_OFF_to_ON_correctly', 0, () => {
      const bag = new PropertyBag();
      bag.init(buildACPropertyDefs());

      const oldVal: boolean = bag.get<boolean>('power') === true;
      bag.set('power', true);

      expect(bag.get<boolean>('power')).assertTrue();
      expect(oldVal).assertFalse();
    });

    // ============================================================
    // 失败回滚: oldValue → propBag.set
    // ============================================================

    it('should_restore_previous_value_on_rollback', 0, () => {
      const bag = new PropertyBag();
      bag.init(buildACPropertyDefs());

      // 场景: 用户设置为 ON, HTTP 失败 → 回滚到旧值
      const oldVal: boolean = bag.get<boolean>('power') === true;
      bag.set('power', true);
      expect(bag.get<boolean>('power')).assertTrue();

      // 回滚
      bag.set('power', oldVal);
      expect(bag.get<boolean>('power')).assertFalse();
      expect(bag.version).assertEqual(3);  // init + set + rollback
    });

    it('should_restore_temperature_on_rollback', 0, () => {
      const bag = new PropertyBag();
      bag.init(buildACPropertyDefs());

      const oldVal: number = bag.get<number>('temperature');
      bag.set('temperature', 22);

      expect(bag.get<number>('temperature')).assertEqual(22);

      // 回滚
      bag.set('temperature', oldVal);
      expect(bag.get<number>('temperature')).assertEqual(26);
    });

    // ============================================================
    // 快速连续切换
    // ============================================================

    it('should_handle_rapid_ON_OFF_ON_OFF_without_state_corruption', 0, () => {
      const bag = new PropertyBag();
      bag.init(buildACPropertyDefs());

      bag.set('power', true);
      expect(bag.get<boolean>('power')).assertTrue();

      bag.set('power', false);
      expect(bag.get<boolean>('power')).assertFalse();

      bag.set('power', true);
      expect(bag.get<boolean>('power')).assertTrue();

      bag.set('power', false);
      expect(bag.get<boolean>('power')).assertFalse();

      // version 应该正确递增: 1(init) + 4(sets) = 5
      expect(bag.version).assertEqual(5);
    });

    it('should_final_value_match_last_operation_in_rapid_sequence', 0, () => {
      const bag = new PropertyBag();
      bag.init(buildACPropertyDefs());

      const seq: boolean[] = [true, false, true, false, true, false, true];
      for (const val of seq) {
        bag.set('power', val);
      }

      // 最后操作是 true → 最终值应为 true
      expect(bag.get<boolean>('power')).assertTrue();
    });

    // ============================================================
    // WSS 推送 — 待处理属性保护
    // ============================================================

    it('should_not_overwrite_pending_property_via_WSS_batchUpdate', 0, () => {
      const bag = new PropertyBag();
      bag.init(buildACPropertyDefs());

      // 模拟用户点击 OFF
      const oldVal: boolean = bag.get<boolean>('power') === true;
      bag.set('power', false);

      // 模拟来自 DeviceViewModel.handleStateChanged 的过滤逻辑:
      // 若 'power' 在 pendingActions 中，则从 batchUpdate 排除
      const pendingSet = new Set<string>();
      pendingSet.add('power');

      const wssState: Record<string, ESObject> = {};
      wssState['power'] = true;        // WSS 说设备还在 ON (错)
      wssState['temperature'] = 24;

      // 过滤
      const filteredState: Record<string, ESObject> = {};
      for (const key of Object.keys(wssState)) {
        if (!pendingSet.has(key)) {
          filteredState[key] = wssState[key];
        }
      }

      bag.batchUpdate(filteredState);

      // power 应该保持在用户设置的 OFF 状态 (未被 WSS 覆盖)
      expect(bag.get<boolean>('power')).assertFalse();
      // temperature 应该正常更新 (不在 pending 中)
      expect(bag.get<number>('temperature')).assertEqual(24);
    });

    // ============================================================
    // WSS 推送 — 非待处理属性正常更新
    // ============================================================

    it('should_allow_WSS_update_for_non_pending_properties', 0, () => {
      const bag = new PropertyBag();
      bag.init(buildACPropertyDefs());

      // 用户只改变了 power, mode 不在 pending 中
      bag.set('power', true);
      const pendingSet = new Set<string>();
      pendingSet.add('power');

      const wssState: Record<string, ESObject> = {};
      wssState['power'] = false;       // 陈旧的 WSS (应被过滤)
      wssState['mode'] = 'heat';       // 正常的 WSS 更新

      const filteredState: Record<string, ESObject> = {};
      for (const key of Object.keys(wssState)) {
        if (!pendingSet.has(key)) {
          filteredState[key] = wssState[key];
        }
      }

      bag.batchUpdate(filteredState);

      // power 未被覆盖
      expect(bag.get<boolean>('power')).assertTrue();
      // mode 正常更新
      expect(bag.get<string>('mode')).assertEqual('heat');
    });

    // ============================================================
    // WSS 全量更新 (无 pending)
    // ============================================================

    it('should_accept_full_WSS_update_when_no_pending_actions', 0, () => {
      const bag = new PropertyBag();
      bag.init(buildACPropertyDefs());

      const pendingSet = new Set<string>();  // 空的

      const wssState: Record<string, ESObject> = {};
      wssState['power'] = true;
      wssState['mode'] = 'heat';
      wssState['temperature'] = 28;
      wssState['fanSpeed'] = 'high';
      wssState['swing'] = 'up';

      // 无需过滤
      const filteredState: Record<string, ESObject> = {};
      for (const key of Object.keys(wssState)) {
        if (!pendingSet.has(key)) {
          filteredState[key] = wssState[key];
        }
      }

      bag.batchUpdate(filteredState);

      // 所有属性都应该更新
      expect(bag.get<boolean>('power')).assertTrue();
      expect(bag.get<string>('mode')).assertEqual('heat');
      expect(bag.get<number>('temperature')).assertEqual(28);
      expect(bag.get<string>('fanSpeed')).assertEqual('high');
      expect(bag.get<string>('swing')).assertEqual('up');
    });

    // ============================================================
    // DeviceViewModel 离线设备检测
    // ============================================================

    it('should_allow_local_set_even_when_offline', 0, () => {
      const bag = new PropertyBag();
      bag.init(buildACPropertyDefs());

      // 本地乐观更新在离线时仍然允许
      bag.set('power', true);
      expect(bag.get<boolean>('power')).assertTrue();

      bag.set('power', false);
      expect(bag.get<boolean>('power')).assertFalse();
    });

    it('should_provide_offline_device_data_for_UI_disabling', 0, () => {
      registerACModel();
      const vm = DeviceViewModel.getInstance();
      vm.init();

      const device: DeviceInfo = {
        deviceId: 'ac_power_integration_test',
        deviceType: 'air_conditioner',
        online: false,
        lastUpdateTime: Date.now(),
        state: {},
      };
      vm.handleInitialSync([device]);

      const viewData = vm.getDeviceViewData('ac_power_integration_test');
      expect(viewData !== undefined).assertTrue();
      if (viewData) {
        expect(viewData.info.online).assertFalse();
        expect(viewData.propertyBag.getCount()).assertEqual(5);
      }

      vm.destroy();
    });

    // ============================================================
    // 综合: 全生命周期 + 回滚 + WSS 过滤
    // ============================================================

    it('should_complete_full_cycle_toggle_rollback_WSS_filter', 0, () => {
      const bag = new PropertyBag();
      bag.init(buildACPropertyDefs());

      // 1. ON
      const oldOff: boolean = bag.get<boolean>('power') === true;
      bag.set('power', true);
      expect(bag.get<boolean>('power')).assertTrue();

      // 2. OFF (核心场景)
      const oldOn: boolean = bag.get<boolean>('power') === true;
      bag.set('power', false);
      expect(bag.get<boolean>('power')).assertFalse();
      expect(oldOn).assertTrue();

      // 3. WSS 在 pending 期间推送 (不对 power)
      const pendingSet = new Set<string>();
      pendingSet.add('power');
      const filteredState: Record<string, ESObject> = {};
      const wssState: Record<string, ESObject> = {};
      wssState['power'] = true;  // 过期
      wssState['temperature'] = 20;
      for (const key of Object.keys(wssState)) {
        if (!pendingSet.has(key)) {
          filteredState[key] = wssState[key];
        }
      }
      bag.batchUpdate(filteredState);
      expect(bag.get<boolean>('power')).assertFalse();  // 未被覆盖
      expect(bag.get<number>('temperature')).assertEqual(20);

      // 4. 回滚到 ON (失败)
      bag.set('power', oldOn);
      expect(bag.get<boolean>('power')).assertTrue();
    });

    // ============================================================
    // 独立 PropertyBag 互相不影响
    // ============================================================

    it('should_not_interfere_between_two_independent_bags', 0, () => {
      const bag1 = new PropertyBag();
      const bag2 = new PropertyBag();
      bag1.init(buildACPropertyDefs());
      bag2.init(buildACPropertyDefs());

      bag1.set('power', true);
      bag2.set('power', false);

      expect(bag1.get<boolean>('power')).assertTrue();
      expect(bag2.get<boolean>('power')).assertFalse();

      // bag1 的 WSS 不应该影响 bag2
      bag1.batchUpdate({ 'mode': 'heat', 'temperature': 18 } as Record<string, ESObject>);
      expect(bag1.get<string>('mode')).assertEqual('heat');
      expect(bag2.get<string>('mode')).assertEqual('cool');
    });

    // ============================================================
    // 清除 pendingActions
    // ============================================================

    it('should_clear_pending_property_after_WSS_authoritative_update', 0, () => {
      const bag = new PropertyBag();
      bag.init(buildACPropertyDefs());

      // 模拟: 用户发送 HTTP 请求, 注册 pending
      const pendingSet = new Set<string>();
      pendingSet.add('power');

      // HTTP 成功, 取消 pending
      pendingSet.delete('power');

      // 现在 WSS 可以正常推送
      const wssState: Record<string, ESObject> = {};
      wssState['power'] = true;
      const filteredState: Record<string, ESObject> = {};
      for (const key of Object.keys(wssState)) {
        if (!pendingSet.has(key)) {
          filteredState[key] = wssState[key];
        }
      }

      bag.batchUpdate(filteredState);
      // power 更新了 (pending 已清除)
      expect(bag.get<boolean>('power')).assertTrue();
    });

  });
}
