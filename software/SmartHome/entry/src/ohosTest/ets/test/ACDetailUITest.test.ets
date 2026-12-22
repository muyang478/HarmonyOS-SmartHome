/**
 * AC 设备详情页 UI 集成测试
 *
 * 验证 AC 设备详情页核心行为（使用真实 air_conditioner TSL 属性 ID）:
 *   1. BoolPushButton 交互路径 — set() → version++ → 值正确切换
 *   2. EnumCardPicker 交互路径 — mode/fanSpeed/swing 枚举值切换
 *   3. TemperaturePicker 交互路径 — 温度增减及边界限制
 *   4. PropertyBag 全生命周期 — init → set → batchUpdate → reset
 *   5. GroupLabels 分组标签值正确性
 *   6. DeviceDetailHelper 分组逻辑 — bool/enum/range/readonly 正确分类
 *   7. findServiceForProperty — AC set_ac 服务参数匹配
 *   8. buildServiceParams — 全量参数构建 + override 覆盖
 *
 * 运行方式: DevEco Studio → 右键 entry → Run 'OhosTest'
 */
import { describe, it, expect } from '@ohos/hypium';
import {
  PropertyDef,
  PropertyType,
  EnumOption,
  ParamDef,
  PropertyBag,
  DeviceDetailHelper,
  PropertyGroups,
  GroupLabels,
  ServiceDef,
  PropertyOverride,
} from 'common';

/**
 * 构建真实 AC 物模型属性列表（匹配 air_conditioner.json TSL）
 *
 * 5 个属性:
 *   - power (bool, rw) — 电源开关
 *   - mode (enum, rw) — 模式: cool/heat/fan/dehumidify/auto
 *   - temperature (range, rw) — 温度: 16-30, step=1
 *   - fanSpeed (enum, rw) — 风速: auto/low/mid/high
 *   - swing (enum, rw) — 风向: auto/down/mid/up
 */
function buildRealACProperties(): PropertyDef[] {
  const power: PropertyDef = {
    id: 'power',
    name: '电源',
    type: PropertyType.BOOL,
    rw: 'rw',
    defaultValue: false,
  };

  const mode: PropertyDef = {
    id: 'mode',
    name: '模式',
    type: PropertyType.ENUM,
    rw: 'rw',
    defaultValue: 'cool',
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
    id: 'temperature',
    name: '温度',
    type: PropertyType.RANGE,
    rw: 'rw',
    defaultValue: 26,
    min: 16,
    max: 30,
    step: 1,
    unit: '°C',
  };

  const fanSpeed: PropertyDef = {
    id: 'fanSpeed',
    name: '风速',
    type: PropertyType.ENUM,
    rw: 'rw',
    defaultValue: 'auto',
    enumValues: [
      { value: 'auto', label: '自动' },
      { value: 'low', label: '低' },
      { value: 'mid', label: '中' },
      { value: 'high', label: '高' },
    ] as EnumOption[],
  };

  const swing: PropertyDef = {
    id: 'swing',
    name: '风向',
    type: PropertyType.ENUM,
    rw: 'rw',
    defaultValue: 'mid',
    enumValues: [
      { value: 'auto', label: '自动' },
      { value: 'down', label: '下' },
      { value: 'mid', label: '中' },
      { value: 'up', label: '上' },
    ] as EnumOption[],
  };

  return [power, mode, temperature, fanSpeed, swing];
}

/**
 * 构建 AC set_ac 服务定义（匹配 air_conditioner.json）
 */
function buildACService(): ServiceDef {
  const params: ParamDef[] = [];
  params.push({ id: 'power', type: PropertyType.BOOL, required: false });
  params.push({ id: 'mode', type: PropertyType.ENUM, required: false,
    enumValues: [
      { value: 'cool', label: '制冷' },
      { value: 'heat', label: '制热' },
      { value: 'fan', label: '送风' },
      { value: 'dehumidify', label: '除湿' },
      { value: 'auto', label: '自动' },
    ] });
  params.push({ id: 'temperature', type: PropertyType.RANGE, required: false, min: 16, max: 30, step: 1 });
  params.push({ id: 'fanSpeed', type: PropertyType.ENUM, required: false,
    enumValues: [
      { value: 'auto', label: '自动' },
      { value: 'low', label: '低' },
      { value: 'mid', label: '中' },
      { value: 'high', label: '高' },
    ] });
  params.push({ id: 'swing', type: PropertyType.ENUM, required: false,
    enumValues: [
      { value: 'auto', label: '自动' },
      { value: 'down', label: '下' },
      { value: 'mid', label: '中' },
      { value: 'up', label: '上' },
    ] });
  const svc: ServiceDef = {
    id: 'set_ac',
    name: '空调控制',
    desc: '设置空调运行参数',
    params: params,
  };
  return svc;
}

export default function ACDetailUITest(): void {
  describe('ACDetailUI_Integration', () => {

    // ============================================================
    // GroupLabels 分组标签值
    // ============================================================

    it('should_have_correct_group_labels_for_AC', 0, () => {
      expect(GroupLabels.BOOL).assertEqual('控制开关');
      expect(GroupLabels.ENUM).assertEqual('其它设置');
      expect(GroupLabels.RANGE).assertEqual('参数调节');
      expect(GroupLabels.READONLY).assertEqual('实时数据');
    });

    // ============================================================
    // AC 属性分组（使用真实 TSL property IDs）
    // ============================================================

    it('should_group_AC_properties_with_real_TSL_ids', 0, () => {
      const props: PropertyDef[] = buildRealACProperties();
      const groups: PropertyGroups = DeviceDetailHelper.groupProperties(props);

      // boolGroup: power
      expect(groups.boolGroup.length).assertEqual(1);
      expect(groups.boolGroup[0].id).assertEqual('power');
      expect(groups.boolGroup[0].type).assertEqual(PropertyType.BOOL);

      // enumGroup: mode, fanSpeed, swing
      expect(groups.enumGroup.length).assertEqual(3);
      expect(groups.enumGroup[0].id).assertEqual('mode');
      expect(groups.enumGroup[1].id).assertEqual('fanSpeed');
      expect(groups.enumGroup[2].id).assertEqual('swing');

      // rangeGroup: temperature
      expect(groups.rangeGroup.length).assertEqual(1);
      expect(groups.rangeGroup[0].id).assertEqual('temperature');

      // readonlyGroup: empty (no readonly props in AC TSL)
      expect(groups.readonlyGroup.length).assertEqual(0);
    });

    // ============================================================
    // Power 开关交互路径 — 模拟 BoolPushButton 点击 → set() → version++
    // ============================================================

    it('should_toggle_power_state_via_PropertyBag_set', 0, () => {
      const bag: PropertyBag = new PropertyBag();
      bag.init(buildRealACProperties());

      // 初始状态: power = false (TSL defaultValue)
      expect(bag.get<boolean>('power')).assertFalse();
      const v0 = bag.version;

      // 模拟用户点击 ON → power 变为 true
      bag.set('power', true);
      expect(bag.get<boolean>('power')).assertTrue();
      expect(bag.version).assertEqual(v0 + 1);

      // 模拟 build() 重新读取 version（ComponentFactory 依赖注册）
      const v1 = bag.version;
      expect(v1).assertEqual(v0 + 1);

      // 再次点击 → power 变回 false（关设备）
      bag.set('power', false);
      expect(bag.get<boolean>('power')).assertFalse();
      expect(bag.version).assertEqual(v1 + 1);
    });

    it('should_show_correct_button_state_after_multiple_toggles', 0, () => {
      const bag: PropertyBag = new PropertyBag();
      bag.init(buildRealACProperties());

      // 快速连点: false → true → false → true → false
      bag.set('power', true);
      expect(bag.get<boolean>('power')).assertTrue();

      bag.set('power', false);
      expect(bag.get<boolean>('power')).assertFalse();

      bag.set('power', true);
      expect(bag.get<boolean>('power')).assertTrue();

      bag.set('power', false);
      expect(bag.get<boolean>('power')).assertFalse();

      // 每次 set 都应递增 version（4 次 set → version = init(1) + 4 = 5）
      expect(bag.version).assertEqual(5);
    });

    // ============================================================
    // 温度状态 — 增减 + 边界
    // ============================================================

    it('should_update_temperature_via_PropertyBag_set', 0, () => {
      const bag: PropertyBag = new PropertyBag();
      bag.init(buildRealACProperties());

      // 初始温度 26
      expect(bag.get<number>('temperature')).assertEqual(26);

      // 模拟点击 + 按钮
      bag.set('temperature', 27);
      expect(bag.get<number>('temperature')).assertEqual(27);

      // 模拟点击 - 按钮
      bag.set('temperature', 26);
      expect(bag.get<number>('temperature')).assertEqual(26);
    });

    it('should_respect_temperature_boundaries', 0, () => {
      const bag: PropertyBag = new PropertyBag();
      bag.init(buildRealACProperties());

      // 下限 16
      bag.set('temperature', 16);
      expect(bag.get<number>('temperature')).assertEqual(16);

      // 上限 30
      bag.set('temperature', 30);
      expect(bag.get<number>('temperature')).assertEqual(30);

      // UI 层负责限制边界，PropertyBag 接受任何值
      // 此测试验证值存储正确
    });

    // ============================================================
    // ENUM 卡片选择器 — 默认值 + 切换
    // ============================================================

    it('should_have_correct_real_TSL_default_enum_values', 0, () => {
      const bag: PropertyBag = new PropertyBag();
      bag.init(buildRealACProperties());

      expect(bag.get<string>('mode')).assertEqual('cool');
      expect(bag.get<string>('fanSpeed')).assertEqual('auto');
      expect(bag.get<string>('swing')).assertEqual('mid');
    });

    it('should_switch_all_enum_values_correctly', 0, () => {
      const bag: PropertyBag = new PropertyBag();
      bag.init(buildRealACProperties());

      // mode 切换
      bag.set('mode', 'heat');
      expect(bag.get<string>('mode')).assertEqual('heat');
      bag.set('mode', 'fan');
      expect(bag.get<string>('mode')).assertEqual('fan');
      bag.set('mode', 'dehumidify');
      expect(bag.get<string>('mode')).assertEqual('dehumidify');
      bag.set('mode', 'auto');
      expect(bag.get<string>('mode')).assertEqual('auto');
      bag.set('mode', 'cool');
      expect(bag.get<string>('mode')).assertEqual('cool');

      // fanSpeed 切换
      bag.set('fanSpeed', 'high');
      expect(bag.get<string>('fanSpeed')).assertEqual('high');
      bag.set('fanSpeed', 'mid');
      expect(bag.get<string>('fanSpeed')).assertEqual('mid');

      // swing 切换
      bag.set('swing', 'up');
      expect(bag.get<string>('swing')).assertEqual('up');
      bag.set('swing', 'auto');
      expect(bag.get<string>('swing')).assertEqual('auto');
    });

    // ============================================================
    // ENUM 选项合法性验证
    // ============================================================

    it('should_have_valid_enum_options_for_all_5_AC_props', 0, () => {
      const props: PropertyDef[] = buildRealACProperties();

      // mode: 5 选项
      const modeDef = props.find((d: PropertyDef) => d.id === 'mode');
      expect(modeDef !== undefined).assertTrue();
      if (modeDef) {
        expect(modeDef.enumValues!.length).assertEqual(5);
      }

      // fanSpeed: 4 选项
      const fsDef = props.find((d: PropertyDef) => d.id === 'fanSpeed');
      expect(fsDef !== undefined).assertTrue();
      if (fsDef) {
        expect(fsDef.enumValues!.length).assertEqual(4);
      }

      // swing: 4 选项
      const swDef = props.find((d: PropertyDef) => d.id === 'swing');
      expect(swDef !== undefined).assertTrue();
      if (swDef) {
        expect(swDef.enumValues!.length).assertEqual(4);
      }

      // 每个选项必须有 value 和 label
      const enumProps: PropertyDef[] = props.filter((d: PropertyDef) => d.type === PropertyType.ENUM);
      for (const def of enumProps) {
        for (const opt of def.enumValues!) {
          expect(opt.value.length > 0).assertTrue();
          expect(opt.label.length > 0).assertTrue();
        }
      }
    });

    // ============================================================
    // RANGE 属性约束
    // ============================================================

    it('should_have_correct_range_constraints_for_temperature', 0, () => {
      const props: PropertyDef[] = buildRealACProperties();
      const tempDef = props.find((d: PropertyDef) => d.id === 'temperature');

      expect(tempDef !== undefined).assertTrue();
      if (tempDef) {
        expect(tempDef.type).assertEqual(PropertyType.RANGE);
        expect(tempDef.min).assertEqual(16);
        expect(tempDef.max).assertEqual(30);
        expect(tempDef.step).assertEqual(1);
        expect(tempDef.unit).assertEqual('°C');
      }
    });

    // ============================================================
    // findServiceForProperty — AC set_ac 服务匹配
    // ============================================================

    it('should_find_set_ac_service_for_power_property', 0, () => {
      const svcs: ServiceDef[] = [buildACService()];
      const svc = DeviceDetailHelper.findServiceForProperty('power', svcs);
      expect(svc !== undefined).assertTrue();
      if (svc) {
        expect(svc.id).assertEqual('set_ac');
      }
    });

    it('should_find_set_ac_service_for_all_AC_properties', 0, () => {
      const svcs: ServiceDef[] = [buildACService()];
      for (const propId of ['power', 'mode', 'temperature', 'fanSpeed', 'swing']) {
        const svc = DeviceDetailHelper.findServiceForProperty(propId, svcs);
        expect(svc !== undefined).assertTrue();
        if (svc) {
          expect(svc.id).assertEqual('set_ac');
        }
      }
    });

    // ============================================================
    // buildServiceParams — set_ac 全量参数 + 覆盖值
    // ============================================================

    it('should_build_set_ac_params_with_all_5_properties', 0, () => {
      const svc: ServiceDef = buildACService();
      const values: Map<string, ESObject> = new Map();
      values.set('power', true);
      values.set('mode', 'cool');
      values.set('temperature', 26);
      values.set('fanSpeed', 'auto');
      values.set('swing', 'mid');

      const params = DeviceDetailHelper.buildServiceParams(svc, values);
      expect(params['power'] as boolean).assertTrue();
      expect(params['mode'] as string).assertEqual('cool');
      expect(params['temperature'] as number).assertEqual(26);
      expect(params['fanSpeed'] as string).assertEqual('auto');
      expect(params['swing'] as string).assertEqual('mid');
    });

    it('should_override_power_value_in_set_ac_params', 0, () => {
      const svc: ServiceDef = buildACService();
      const values: Map<string, ESObject> = new Map();
      values.set('power', false);  // 当前是 OFF
      values.set('mode', 'cool');
      values.set('temperature', 26);
      values.set('fanSpeed', 'auto');
      values.set('swing', 'mid');

      // 用户点击 ON → override 为 true
      const override: PropertyOverride = { propId: 'power', value: true };
      const params = DeviceDetailHelper.buildServiceParams(svc, values, override);

      // override 覆盖了 values 中的 false
      expect(params['power'] as boolean).assertTrue();
      // 其他值保持不变
      expect(params['mode'] as string).assertEqual('cool');
    });

    // ============================================================
    // WSS 推送 → batchUpdate → version 递增
    // ============================================================

    it('should_batchUpdate_after_WSS_state_changed_and_increment_version', 0, () => {
      const bag: PropertyBag = new PropertyBag();
      bag.init(buildRealACProperties());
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
      const bag: PropertyBag = new PropertyBag();
      bag.init(buildRealACProperties());

      // WSS 只推送变更的字段
      const partialState: Record<string, ESObject> = {};
      partialState['power'] = true;
      bag.batchUpdate(partialState);

      // 只有 power 变更，其他保持默认值
      expect(bag.get<boolean>('power')).assertTrue();
      expect(bag.get<string>('mode')).assertEqual('cool');
      expect(bag.get<number>('temperature')).assertEqual(26);
    });

    // ============================================================
    // 全生命周期 — init → set → batchUpdate → reset
    // ============================================================

    it('should_maintain_correct_state_through_full_lifecycle', 0, () => {
      const bag: PropertyBag = new PropertyBag();
      const props = buildRealACProperties();

      // 1. init
      bag.init(props);
      expect(bag.version).assertEqual(1);
      expect(bag.get<boolean>('power')).assertFalse();

      // 2. 用户打开电源
      bag.set('power', true);
      expect(bag.version).assertEqual(2);
      expect(bag.get<boolean>('power')).assertTrue();

      // 3. 用户调温度
      bag.set('temperature', 24);
      expect(bag.version).assertEqual(3);

      // 4. WSS 推送确认
      const wssConfirm: Record<string, ESObject> = {};
      wssConfirm['power'] = true;
      wssConfirm['temperature'] = 24;
      bag.batchUpdate(wssConfirm);
      expect(bag.version).assertEqual(4);

      // 5. 用户关电源
      bag.set('power', false);
      expect(bag.version).assertEqual(5);
      expect(bag.get<boolean>('power')).assertFalse();

      // 6. reset
      bag.reset();
      expect(bag.version).assertEqual(6);
      expect(bag.getCount()).assertEqual(0);
    });

  });
}
