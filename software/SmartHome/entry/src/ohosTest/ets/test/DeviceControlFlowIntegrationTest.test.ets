/**
 * 设备控制流集成测试 — AC 完整控制链路验证
 *
 * 覆盖从用户交互动 WSS 推送的完整数据流:
 *   1. PropertyBag 初始化（5 个 AC TSL 属性）
 *   2. 用户点击 → propBag.set() → version 递增 → 值正确
 *   3. onPropertyChanged → findServiceForProperty → buildServiceParams
 *   4. set_ac 服务参数完整性（5 个 param）
 *   5. WSS STATE_CHANGED → batchUpdate → version 递增 → 值正确
 *   6. 只读操作不递增 version
 *   7. 多次操作序列的正确性
 *
 * 运行方式: DevEco Studio → 右键 entry → Run 'OhosTest'
 */
import { describe, it, expect } from '@ohos/hypium';
import {
  PropertyBag,
  PropertyDef,
  PropertyType,
  EnumOption,
  ServiceDef,
  ParamDef,
  DeviceDetailHelper,
  ThingModelDef,
  ThingModelRegistry,
  PropertyOverride,
} from 'common';

/**
 * 构建真实 AC 物模型定义（匹配 air_conditioner.json TSL）
 */
function buildACThingModelDef(): ThingModelDef {
  return {
    deviceType: 'air_conditioner',
    name: '智能空调',
    icon: '❄️',
    version: '1.0.0',
    properties: buildACPropertyDefs(),
    services: [buildACServiceDef()],
    events: [],
  };
}

function buildACPropertyDefs(): PropertyDef[] {
  return [
    {
      id: 'power', name: '电源', type: PropertyType.BOOL, rw: 'rw', defaultValue: false,
    },
    {
      id: 'mode', name: '模式', type: PropertyType.ENUM, rw: 'rw', defaultValue: 'cool',
      forceSegment: true,
      enumValues: [
        { value: 'cool', label: '制冷', icon: '❄️' },
        { value: 'heat', label: '制热', icon: '🔥' },
        { value: 'fan', label: '送风', icon: '🌀' },
        { value: 'dehumidify', label: '除湿', icon: '💧' },
        { value: 'auto', label: '自动', icon: '🤖' },
      ] as EnumOption[],
    },
    {
      id: 'temperature', name: '温度', type: PropertyType.RANGE, rw: 'rw',
      defaultValue: 26, min: 16, max: 30, step: 1, unit: '°C',
    },
    {
      id: 'fanSpeed', name: '风速', type: PropertyType.ENUM, rw: 'rw', defaultValue: 'auto',
      enumValues: [
        { value: 'auto', label: '自动' },
        { value: 'low', label: '低' },
        { value: 'mid', label: '中' },
        { value: 'high', label: '高' },
      ] as EnumOption[],
    },
    {
      id: 'swing', name: '风向', type: PropertyType.ENUM, rw: 'rw', defaultValue: 'mid',
      enumValues: [
        { value: 'auto', label: '自动' },
        { value: 'down', label: '下' },
        { value: 'mid', label: '中' },
        { value: 'up', label: '上' },
      ] as EnumOption[],
    },
  ];
}

function buildACServiceDef(): ServiceDef {
  return {
    id: 'set_ac',
    name: '空调控制',
    desc: '设置空调运行参数',
    params: [
      { id: 'power', type: PropertyType.BOOL, required: false },
      { id: 'mode', type: PropertyType.ENUM, required: false,
        enumValues: [
          { value: 'cool', label: '制冷' }, { value: 'heat', label: '制热' },
          { value: 'fan', label: '送风' }, { value: 'dehumidify', label: '除湿' },
          { value: 'auto', label: '自动' },
        ] },
      { id: 'temperature', type: PropertyType.RANGE, required: false, min: 16, max: 30 },
      { id: 'fanSpeed', type: PropertyType.ENUM, required: false,
        enumValues: [
          { value: 'auto', label: '自动' }, { value: 'low', label: '低' },
          { value: 'mid', label: '中' }, { value: 'high', label: '高' },
        ] },
      { id: 'swing', type: PropertyType.ENUM, required: false,
        enumValues: [
          { value: 'auto', label: '自动' }, { value: 'down', label: '下' },
          { value: 'mid', label: '中' }, { value: 'up', label: '上' },
        ] },
    ],
  };
}

export default function DeviceControlFlowIntegrationTest(): void {
  describe('DeviceControlFlow_Integration', () => {

    // ============================================================
    // 1. PropertyBag 初始化
    // ============================================================

    it('should_init_AC_PropertyBag_with_all_5_TSL_properties', 0, () => {
      const bag = new PropertyBag();
      bag.init(buildACPropertyDefs());

      expect(bag.getCount()).assertEqual(5);
      expect(bag.hasKey('power')).assertTrue();
      expect(bag.hasKey('mode')).assertTrue();
      expect(bag.hasKey('temperature')).assertTrue();
      expect(bag.hasKey('fanSpeed')).assertTrue();
      expect(bag.hasKey('swing')).assertTrue();
      expect(bag.version).assertEqual(1);
    });

    it('should_have_correct_TSL_default_values', 0, () => {
      const bag = new PropertyBag();
      bag.init(buildACPropertyDefs());

      expect(bag.get<boolean>('power')).assertFalse();
      expect(bag.get<string>('mode')).assertEqual('cool');
      expect(bag.get<number>('temperature')).assertEqual(26);
      expect(bag.get<string>('fanSpeed')).assertEqual('auto');
      expect(bag.get<string>('swing')).assertEqual('mid');
    });

    // ============================================================
    // 2. Power toggle: 用户点击 → propBag.set() → version++
    // ============================================================

    it('should_toggle_power_ON_and_increment_version', 0, () => {
      const bag = new PropertyBag();
      bag.init(buildACPropertyDefs());

      const v0 = bag.version;
      bag.set('power', true);

      expect(bag.get<boolean>('power')).assertTrue();
      expect(bag.version).assertEqual(v0 + 1);
    });

    it('should_toggle_power_OFF_and_increment_version', 0, () => {
      const bag = new PropertyBag();
      bag.init(buildACPropertyDefs());

      // 先 ON
      bag.set('power', true);
      const vAfterOn = bag.version;

      // 再 OFF
      bag.set('power', false);
      expect(bag.get<boolean>('power')).assertFalse();
      expect(bag.version).assertEqual(vAfterOn + 1);
    });

    it('should_toggle_power_multiple_times_correctly', 0, () => {
      const bag = new PropertyBag();
      bag.init(buildACPropertyDefs());

      // OFF → ON
      bag.set('power', true);
      expect(bag.get<boolean>('power')).assertTrue();

      // ON → OFF
      bag.set('power', false);
      expect(bag.get<boolean>('power')).assertFalse();

      // OFF → ON
      bag.set('power', true);
      expect(bag.get<boolean>('power')).assertTrue();

      // ON → OFF
      bag.set('power', false);
      expect(bag.get<boolean>('power')).assertFalse();

      // 4 次 set + 1 init = version 5
      expect(bag.version).assertEqual(5);
    });

    // ============================================================
    // 3. Mode change
    // ============================================================

    it('should_update_mode_via_propBag_set', 0, () => {
      const bag = new PropertyBag();
      bag.init(buildACPropertyDefs());

      bag.set('mode', 'heat');
      expect(bag.get<string>('mode')).assertEqual('heat');

      bag.set('mode', 'dehumidify');
      expect(bag.get<string>('mode')).assertEqual('dehumidify');
    });

    // ============================================================
    // 4. Temperature change
    // ============================================================

    it('should_update_temperature_via_propBag_set', 0, () => {
      const bag = new PropertyBag();
      bag.init(buildACPropertyDefs());

      bag.set('temperature', 28);
      expect(bag.get<number>('temperature')).assertEqual(28);

      bag.set('temperature', 18);
      expect(bag.get<number>('temperature')).assertEqual(18);
    });

    it('should_accept_min_and_max_temperature_values', 0, () => {
      const bag = new PropertyBag();
      bag.init(buildACPropertyDefs());

      bag.set('temperature', 16); // min
      expect(bag.get<number>('temperature')).assertEqual(16);

      bag.set('temperature', 30); // max
      expect(bag.get<number>('temperature')).assertEqual(30);
    });

    // ============================================================
    // 5. FanSpeed change
    // ============================================================

    it('should_update_fanSpeed_via_propBag_set', 0, () => {
      const bag = new PropertyBag();
      bag.init(buildACPropertyDefs());

      bag.set('fanSpeed', 'high');
      expect(bag.get<string>('fanSpeed')).assertEqual('high');

      bag.set('fanSpeed', 'low');
      expect(bag.get<string>('fanSpeed')).assertEqual('low');
    });

    // ============================================================
    // 6. Swing change
    // ============================================================

    it('should_update_swing_via_propBag_set', 0, () => {
      const bag = new PropertyBag();
      bag.init(buildACPropertyDefs());

      bag.set('swing', 'up');
      expect(bag.get<string>('swing')).assertEqual('up');

      bag.set('swing', 'auto');
      expect(bag.get<string>('swing')).assertEqual('auto');
    });

    // ============================================================
    // 7. findServiceForProperty — set_ac 服务匹配
    // ============================================================

    it('should_find_set_ac_service_for_all_5_properties', 0, () => {
      const svcs: ServiceDef[] = [buildACServiceDef()];

      for (const propId of ['power', 'mode', 'temperature', 'fanSpeed', 'swing']) {
        const svc = DeviceDetailHelper.findServiceForProperty(propId, svcs);
        expect(svc !== undefined).assertTrue();
        if (svc) {
          expect(svc.id).assertEqual('set_ac');
        }
      }
    });

    it('should_return_undefined_for_unknown_property', 0, () => {
      const svcs: ServiceDef[] = [buildACServiceDef()];
      const svc = DeviceDetailHelper.findServiceForProperty('unknownProp', svcs);
      expect(svc).assertEqual(undefined);
    });

    // ============================================================
    // 8. buildServiceParams — set_ac 完整参数构建
    // ============================================================

    it('should_build_set_ac_params_with_all_5_properties', 0, () => {
      const svc = buildACServiceDef();
      const values: Map<string, ESObject> = new Map();
      values.set('power', true);
      values.set('mode', 'cool');
      values.set('temperature', 26);
      values.set('fanSpeed', 'auto');
      values.set('swing', 'mid');

      const params = DeviceDetailHelper.buildServiceParams(svc, values);

      expect(Object.keys(params).length).assertEqual(5);
      expect(params['power'] as boolean).assertTrue();
      expect(params['mode'] as string).assertEqual('cool');
      expect(params['temperature'] as number).assertEqual(26);
      expect(params['fanSpeed'] as string).assertEqual('auto');
      expect(params['swing'] as string).assertEqual('mid');
    });

    it('should_override_single_property_in_set_ac_params', 0, () => {
      const svc = buildACServiceDef();
      const values: Map<string, ESObject> = new Map();
      values.set('power', false);
      values.set('mode', 'cool');
      values.set('temperature', 26);
      values.set('fanSpeed', 'auto');
      values.set('swing', 'mid');

      // 用户点击 power → override 为 true
      const override: PropertyOverride = { propId: 'power', value: true };
      const params = DeviceDetailHelper.buildServiceParams(svc, values, override);

      expect(params['power'] as boolean).assertTrue();
      expect(params['mode'] as string).assertEqual('cool');
    });

    it('should_override_mode_in_set_ac_params', 0, () => {
      const svc = buildACServiceDef();
      const values: Map<string, ESObject> = new Map();
      values.set('power', true);
      values.set('mode', 'cool');
      values.set('temperature', 26);
      values.set('fanSpeed', 'auto');
      values.set('swing', 'mid');

      // 用户切换模式 → override 为 heat
      const override: PropertyOverride = { propId: 'mode', value: 'heat' };
      const params = DeviceDetailHelper.buildServiceParams(svc, values, override);

      expect(params['mode'] as string).assertEqual('heat');
      expect(params['power'] as boolean).assertTrue();
    });

    // ============================================================
    // 9. 模拟 saveAction 参数构建流程
    //    (对应 DeviceDetailPage.onPropertyChanged → sendAction)
    // ============================================================

    it('should_build_sendAction_params_for_power_toggle', 0, () => {
      const bag = new PropertyBag();
      bag.init(buildACPropertyDefs());
      const model = buildACThingModelDef();

      // 用户点击 power 按钮 → 乐观更新
      bag.set('power', true);

      // onPropertyChanged: 查找服务
      const service = DeviceDetailHelper.findServiceForProperty('power', model.services);
      expect(service !== undefined).assertTrue();
      expect(service!.id).assertEqual('set_ac');

      // 构建所有当前值
      const values: Map<string, ESObject> = new Map();
      for (const def of bag.getAllDefs()) {
        values.set(def.id, bag.get(def.id));
      }

      // 构建 params（含 override）
      const params = DeviceDetailHelper.buildServiceParams(service!, values,
        { propId: 'power', value: true });

      // 验证参数完整性
      expect(params['power'] as boolean).assertTrue();
      expect(params['mode'] as string).assertEqual('cool');
      expect(params['temperature'] as number).assertEqual(26);
      expect(params['fanSpeed'] as string).assertEqual('auto');
      expect(params['swing'] as string).assertEqual('mid');
    });

    it('should_build_sendAction_params_for_temperature_change', 0, () => {
      const bag = new PropertyBag();
      bag.init(buildACPropertyDefs());
      const model = buildACThingModelDef();

      // 用户调节温度
      bag.set('temperature', 24);

      const service = DeviceDetailHelper.findServiceForProperty('temperature', model.services);
      expect(service !== undefined).assertTrue();

      const values: Map<string, ESObject> = new Map();
      for (const def of bag.getAllDefs()) {
        values.set(def.id, bag.get(def.id));
      }

      const params = DeviceDetailHelper.buildServiceParams(service!, values,
        { propId: 'temperature', value: 24 });

      expect(params['temperature'] as number).assertEqual(24);
      expect(params['power'] as boolean).assertFalse(); // 未变更，默认值
    });

    // ============================================================
    // 10. WSS 推送 → batchUpdate
    // ============================================================

    it('should_handle_WSS_batchUpdate_and_verify_version', 0, () => {
      const bag = new PropertyBag();
      bag.init(buildACPropertyDefs());
      const vBefore = bag.version;

      // 模拟 WSS DEVICE_STATE_CHANGED 推送
      const wssState: Record<string, ESObject> = {};
      wssState['power'] = true;
      wssState['mode'] = 'heat';
      wssState['temperature'] = 28;
      wssState['fanSpeed'] = 'high';
      wssState['swing'] = 'up';
      bag.batchUpdate(wssState);

      expect(bag.version).assertEqual(vBefore + 1);
      expect(bag.get<boolean>('power')).assertTrue();
      expect(bag.get<string>('mode')).assertEqual('heat');
      expect(bag.get<number>('temperature')).assertEqual(28);
      expect(bag.get<string>('fanSpeed')).assertEqual('high');
      expect(bag.get<string>('swing')).assertEqual('up');
    });

    it('should_handle_partial_WSS_state_update', 0, () => {
      const bag = new PropertyBag();
      bag.init(buildACPropertyDefs());

      // WSS 只推送变更的字段
      const partialState: Record<string, ESObject> = {};
      partialState['power'] = true;
      partialState['temperature'] = 30;
      bag.batchUpdate(partialState);

      expect(bag.get<boolean>('power')).assertTrue();
      expect(bag.get<number>('temperature')).assertEqual(30);
      // 其他字段保持不变
      expect(bag.get<string>('mode')).assertEqual('cool');
    });

    // ============================================================
    // 11. 多次操作的版本跟踪
    // ============================================================

    it('should_track_version_through_sequence_of_operations', 0, () => {
      const bag = new PropertyBag();
      bag.init(buildACPropertyDefs());
      expect(bag.version).assertEqual(1);  // init

      bag.set('power', true);
      expect(bag.version).assertEqual(2);  // set power

      bag.set('mode', 'heat');
      expect(bag.version).assertEqual(3);  // set mode

      const updates1: Record<string, ESObject> = {};
      updates1['temperature'] = 24;
      updates1['fanSpeed'] = 'low';
      bag.batchUpdate(updates1);
      expect(bag.version).assertEqual(4);  // batchUpdate

      bag.set('power', false);
      expect(bag.version).assertEqual(5);  // set power OFF

      const updates2: Record<string, ESObject> = {};
      updates2['power'] = false;
      updates2['mode'] = 'heat';
      updates2['temperature'] = 24;
      bag.batchUpdate(updates2);
      expect(bag.version).assertEqual(6);  // WSS confirm
    });

    // ============================================================
    // 12. 只读操作不递增 version
    // ============================================================

    it('should_not_increment_version_on_readonly_operations', 0, () => {
      const bag = new PropertyBag();
      bag.init(buildACPropertyDefs());
      const v = bag.version;

      bag.get<boolean>('power');
      bag.get<string>('mode');
      bag.getDef('temperature');
      bag.getAllDefs();
      bag.hasKey('fanSpeed');
      bag.getKeys();
      bag.getCount();
      bag.toObject();

      expect(bag.version).assertEqual(v);
    });

    // ============================================================
    // 13. ThingModelRegistry 物模型注册
    // ============================================================

    it('should_register_and_retrieve_AC_thing_model', 0, () => {
      const registry = ThingModelRegistry.getInstance();
      registry.register(buildACThingModelDef());

      const model = registry.getModel('air_conditioner');
      expect(model !== undefined).assertTrue();
      if (model) {
        expect(model.deviceType).assertEqual('air_conditioner');
        expect(model.properties.length).assertEqual(5);
        expect(model.services.length).assertEqual(1);
        expect(model.services[0].id).assertEqual('set_ac');
        expect(model.services[0].params.length).assertEqual(5);
      }
    });

    // ============================================================
    // 14. 完整控制流: init → toggle → sendAction → WSS confirm
    // ============================================================

    it('should_execute_full_control_flow_power_ON_then_OFF', 0, () => {
      const bag = new PropertyBag();
      bag.init(buildACPropertyDefs());
      const model = buildACThingModelDef();

      // --- 用户打开空调 ---
      bag.set('power', true);
      expect(bag.get<boolean>('power')).assertTrue();

      const service = DeviceDetailHelper.findServiceForProperty('power', model.services);
      expect(service !== undefined).assertTrue();

      const values1: Map<string, ESObject> = new Map();
      for (const def of bag.getAllDefs()) {
        values1.set(def.id, bag.get(def.id));
      }
      const params1 = DeviceDetailHelper.buildServiceParams(service!, values1,
        { propId: 'power', value: true });
      expect(params1['power'] as boolean).assertTrue();

      // --- WSS 确认 ON ---
      const wssOn: Record<string, ESObject> = {};
      wssOn['power'] = true;
      bag.batchUpdate(wssOn);
      expect(bag.get<boolean>('power')).assertTrue();

      // --- 用户关闭空调（关键场景：修复前此处按钮不更新） ---
      bag.set('power', false);
      expect(bag.get<boolean>('power')).assertFalse();
      expect(bag.version > 1).assertTrue();

      const values2: Map<string, ESObject> = new Map();
      for (const def of bag.getAllDefs()) {
        values2.set(def.id, bag.get(def.id));
      }
      const params2 = DeviceDetailHelper.buildServiceParams(service!, values2,
        { propId: 'power', value: false });
      expect(params2['power'] as boolean).assertFalse();

      // --- WSS 确认 OFF ---
      const wssOff: Record<string, ESObject> = {};
      wssOff['power'] = false;
      bag.batchUpdate(wssOff);
      expect(bag.get<boolean>('power')).assertFalse();
    });

  });
}
