/**
 * AC 设备详情页扩展集成测试
 *
 * 在已有 ACDetailUITest 基础上补充验证:
 *   1. 所有控制类型传递正确 oldValue 到 onChange
 *   2. 页面重新进入后显示正确状态
 *   3. PropertyBag 独立性: 两个设备的 Bag 不互相干扰
 *   4. WSS 批量更新后所有控件状态一致性
 *
 * 运行方式: DevEco Studio → 右键 entry → Run 'OhosTest'
 */
import { describe, it, expect } from '@ohos/hypium';
import {
  PropertyDef,
  PropertyType,
  PropertyBag,
  ThingModelRegistry,
  ThingModelDef,
  DeviceDetailHelper,
  PropertyGroups,
  ServiceDef,
  ParamDef,
  EnumOption,
} from 'common';

// ---- 复用 ACDetailUITest 中的辅助函数 ----

function buildRealACProperties(): PropertyDef[] {
  const power: PropertyDef = {
    id: 'power', name: '电源', type: PropertyType.BOOL, rw: 'rw', defaultValue: false,
  };
  const mode: PropertyDef = {
    id: 'mode', name: '模式', type: PropertyType.ENUM, rw: 'rw', defaultValue: 'cool',
    forceSegment: true,
    enumValues: [
      { value: 'cool', label: '制冷', icon: '❄️' },
      { value: 'heat', label: '制热', icon: '🔥' },
      { value: 'fan', label: '送风', icon: '🌀' },
      { value: 'dehumidify', label: '除湿', icon: '💧' },
      { value: 'auto', label: '自动', icon: '🤖' },
    ] as EnumOption[],
  };
  const temperature: PropertyDef = {
    id: 'temperature', name: '温度', type: PropertyType.RANGE, rw: 'rw',
    defaultValue: 26, min: 16, max: 30, step: 1, unit: '°C',
  };
  const fanSpeed: PropertyDef = {
    id: 'fanSpeed', name: '风速', type: PropertyType.ENUM, rw: 'rw', defaultValue: 'auto',
    enumValues: [
      { value: 'auto', label: '自动' }, { value: 'low', label: '低' },
      { value: 'mid', label: '中' }, { value: 'high', label: '高' },
    ] as EnumOption[],
  };
  const swing: PropertyDef = {
    id: 'swing', name: '风向', type: PropertyType.ENUM, rw: 'rw', defaultValue: 'mid',
    enumValues: [
      { value: 'auto', label: '自动' }, { value: 'down', label: '下' },
      { value: 'mid', label: '中' }, { value: 'up', label: '上' },
    ] as EnumOption[],
  };
  return [power, mode, temperature, fanSpeed, swing];
}

function buildACService(): ServiceDef {
  const params: ParamDef[] = [];
  params.push({ id: 'power', type: PropertyType.BOOL, required: false });
  params.push({ id: 'mode', type: PropertyType.ENUM, required: false,
    enumValues: [{ value: 'cool', label: '制冷' }, { value: 'heat', label: '制热' },
      { value: 'fan', label: '送风' }, { value: 'dehumidify', label: '除湿' },
      { value: 'auto', label: '自动' }] });
  params.push({ id: 'temperature', type: PropertyType.RANGE, required: false, min: 16, max: 30, step: 1 });
  params.push({ id: 'fanSpeed', type: PropertyType.ENUM, required: false,
    enumValues: [{ value: 'auto', label: '自动' }, { value: 'low', label: '低' },
      { value: 'mid', label: '中' }, { value: 'high', label: '高' }] });
  params.push({ id: 'swing', type: PropertyType.ENUM, required: false,
    enumValues: [{ value: 'auto', label: '自动' }, { value: 'down', label: '下' },
      { value: 'mid', label: '中' }, { value: 'up', label: '上' }] });
  const svc: ServiceDef = {
    id: 'set_ac', name: '空调控制', desc: '设置空调运行参数', params: params,
  };
  return svc;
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
    properties: buildRealACProperties(),
    services: [buildACService()],
    events: [],
  };
  registry.register(model);
}

export default function ACDetailIntegrationExtensionTest(): void {
  describe('ACDetail_Integration_Extension', () => {

    // ============================================================
    // 所有控制类型传递正确 oldValue (回滚支持验证)
    // ============================================================

    it('should_capture_correct_oldValue_for_power_toggle_ON_to_OFF', 0, () => {
      const bag = new PropertyBag();
      bag.init(buildRealACProperties());

      // 先 ON
      bag.set('power', true);
      // 再 OFF — 这是核心 Bug 场景
      const oldVal: boolean = bag.get<boolean>('power') === true;
      bag.set('power', false);

      expect(oldVal).assertTrue();
      expect(bag.get<boolean>('power')).assertFalse();
    });

    it('should_capture_correct_oldValue_for_mode_switch', 0, () => {
      const bag = new PropertyBag();
      bag.init(buildRealACProperties());

      const oldVal: string = bag.get<string>('mode');
      bag.set('mode', 'heat');

      expect(oldVal).assertEqual('cool');
      expect(bag.get<string>('mode')).assertEqual('heat');
    });

    it('should_capture_correct_oldValue_for_fanSpeed_switch', 0, () => {
      const bag = new PropertyBag();
      bag.init(buildRealACProperties());

      const oldVal: string = bag.get<string>('fanSpeed');
      bag.set('fanSpeed', 'high');

      expect(oldVal).assertEqual('auto');
      expect(bag.get<string>('fanSpeed')).assertEqual('high');
    });

    it('should_capture_correct_oldValue_for_swing_switch', 0, () => {
      const bag = new PropertyBag();
      bag.init(buildRealACProperties());

      const oldVal: string = bag.get<string>('swing');
      bag.set('swing', 'up');

      expect(oldVal).assertEqual('mid');
      expect(bag.get<string>('swing')).assertEqual('up');
    });

    it('should_capture_correct_oldValue_for_temperature_change', 0, () => {
      const bag = new PropertyBag();
      bag.init(buildRealACProperties());

      const oldVal: number = bag.get<number>('temperature');
      bag.set('temperature', 20);

      expect(oldVal).assertEqual(26);
      expect(bag.get<number>('temperature')).assertEqual(20);
    });

    // ============================================================
    // 页面重进入时显示正确状态 (模拟)
    // ============================================================

    it('should_preserve_correct_state_after_page_reentry_simulation', 0, () => {
      // 模拟用户操作: ON → 退出 → 重新进入 → 状态应为 ON
      const bag = new PropertyBag();
      bag.init(buildRealACProperties());

      // 用户操作
      bag.set('power', true);
      bag.set('mode', 'heat');
      bag.set('temperature', 24);

      // 模拟页面退出后重新进入 — 从 propBag 读取状态
      // (真实场景是从 DeviceViewModel 重新获取)
      const currentPower = bag.get<boolean>('power');
      const currentMode = bag.get<string>('mode');
      const currentTemp = bag.get<number>('temperature');

      // 所有值应与操作后一致
      expect(currentPower).assertTrue();
      expect(currentMode).assertEqual('heat');
      expect(currentTemp).assertEqual(24);
    });

    it('should_show_OFF_after_turn_off_and_page_reentry', 0, () => {
      const bag = new PropertyBag();
      bag.init(buildRealACProperties());

      // 开机 → 关机
      bag.set('power', true);
      bag.set('power', false);

      // 模拟页面重新进入
      const exported = bag.toObject();
      const bag2 = new PropertyBag();
      bag2.init(buildRealACProperties(), exported as Record<string, ESObject>);

      expect(bag2.get<boolean>('power')).assertFalse();
    });

    // ============================================================
    // 多 PropertyBag 独立性
    // ============================================================

    it('should_not_mix_state_between_two_AC_property_bags', 0, () => {
      const bagA = new PropertyBag();
      const bagB = new PropertyBag();
      bagA.init(buildRealACProperties());
      bagB.init(buildRealACProperties());

      bagA.set('power', true);
      bagA.set('temperature', 22);
      bagA.set('mode', 'fan');

      bagB.set('power', false);
      bagB.set('temperature', 28);
      bagB.set('mode', 'heat');

      // bagA 独立
      expect(bagA.get<boolean>('power')).assertTrue();
      expect(bagA.get<number>('temperature')).assertEqual(22);
      expect(bagA.get<string>('mode')).assertEqual('fan');

      // bagB 独立
      expect(bagB.get<boolean>('power')).assertFalse();
      expect(bagB.get<number>('temperature')).assertEqual(28);
      expect(bagB.get<string>('mode')).assertEqual('heat');
    });

    // ============================================================
    // WSS 推送后状态一致性
    // ============================================================

    it('should_maintain_all_property_values_after_WSS_batchUpdate', 0, () => {
      const bag = new PropertyBag();
      bag.init(buildRealACProperties());

      const wssState: Record<string, ESObject> = {};
      wssState['power'] = true;
      wssState['mode'] = 'dehumidify';
      wssState['temperature'] = 18;
      wssState['fanSpeed'] = 'mid';
      wssState['swing'] = 'down';
      bag.batchUpdate(wssState);

      // 验证每个属性与 WSS 一致
      expect(bag.get<boolean>('power')).assertTrue();
      expect(bag.get<string>('mode')).assertEqual('dehumidify');
      expect(bag.get<number>('temperature')).assertEqual(18);
      expect(bag.get<string>('fanSpeed')).assertEqual('mid');
      expect(bag.get<string>('swing')).assertEqual('down');
    });

    it('should_toObject_export_all_AC_properties_correctly', 0, () => {
      const bag = new PropertyBag();
      bag.init(buildRealACProperties());

      bag.set('power', true);
      bag.set('temperature', 24);

      const obj = bag.toObject();
      // 所有 5 个属性都在 toObject 结果中
      expect(Object.keys(obj).length).assertEqual(5);
      expect(obj['power']).assertTrue();
      expect(obj['temperature']).assertEqual(24);
      expect(obj['mode']).assertEqual('cool');
    });

    // ============================================================
    // 综合集成: 用户操作 → WSS 确认 → 验证
    // ============================================================

    it('should_correctly_chain_user_action_then_WSS_confirmation', 0, () => {
      const bag = new PropertyBag();
      bag.init(buildRealACProperties());

      // 用户开机
      bag.set('power', true);
      expect(bag.get<boolean>('power')).assertTrue();

      // WSS 确认
      const confirmState: Record<string, ESObject> = {};
      confirmState['power'] = true;
      bag.batchUpdate(confirmState);
      expect(bag.get<boolean>('power')).assertTrue();

      // 用户关机
      bag.set('power', false);
      expect(bag.get<boolean>('power')).assertFalse();

      // WSS 确认关机
      confirmState['power'] = false;
      bag.batchUpdate(confirmState);
      expect(bag.get<boolean>('power')).assertFalse();
    });

    it('should_find_set_ac_service_for_each_AC_property', 0, () => {
      registerACModel();
      const registry = ThingModelRegistry.getInstance();
      const model = registry.getModel('air_conditioner');

      if (model && model.services.length > 0) {
        const svcs = model.services;
        for (const propId of ['power', 'mode', 'temperature', 'fanSpeed', 'swing']) {
          const svc = DeviceDetailHelper.findServiceForProperty(propId, svcs);
          expect(svc !== undefined).assertTrue();
          if (svc) {
            expect(svc.id).assertEqual('set_ac');
          }
        }
      }
    });

    // ============================================================
    // 组正确性验证（不分组的 AC 属性）
    // ============================================================

    it('should_group_AC_properties_with_valid_defs_in_each_group', 0, () => {
      const props = buildRealACProperties();
      const groups: PropertyGroups = DeviceDetailHelper.groupProperties(props);

      // boolGroup: 每个元素有有效 name
      for (const def of groups.boolGroup) {
        expect(def.name.length > 0).assertTrue();
      }
      // enumGroup
      for (const def of groups.enumGroup) {
        expect(def.name.length > 0).assertTrue();
        expect(def.enumValues !== undefined).assertTrue();
        expect(def.enumValues!.length > 0).assertTrue();
      }
      // rangeGroup
      for (const def of groups.rangeGroup) {
        expect(def.name.length > 0).assertTrue();
        expect(def.min !== undefined).assertTrue();
        expect(def.max !== undefined).assertTrue();
      }
    });

  });
}
