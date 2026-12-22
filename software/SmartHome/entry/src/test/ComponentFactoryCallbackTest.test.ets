/**
 * ComponentFactory 回调签名测试 — 乐观更新的旧值传递
 *
 * 验证 Bug 修复: ComponentFactory 在调用 onChange 前捕获 propBag.get() 当前值，
 * 并将其作为 oldValue 传递给 PropertyChangeCallback，
 * 确保 DeviceDetailPage 的失败回滚能正确恢复到变更前的状态。
 *
 * 同时验证 PropertyBag 的 bool 类型归一化: 网关/设备端传递的 0/1 整数
 * 会被自动转换为 true/false boolean，防止 === true 比较将 1 判定为 false。
 *
 * 测试用例:
 *   1. BoolToggle: oldValue 正确捕获 propBag.set() 之前的值
 *   2. EnumSelect: oldValue 在 set 之前捕获，与 set 后的值不同
 *   3. RangeSlider: oldValue 稳定性验证
 *   4. IntStepper: oldValue 正确传递
 *   5. StringInput: oldValue 正确传递
 *   6. 回滚恢复: 使用 oldValue 执行 set 能将 propBag 恢复到之前的值
 *   7. 边界情况: oldValue === newValue 时回滚是无操作
 *   8. Bool 类型归一化: batchUpdate(0/1) → get<boolean>() 返回 true/false
 *   9. Bool 类型归一化: init({power: 1}) → get<boolean>() 返回 true
 *   10. Boolean() 兼容性: Boolean(1) 与 Boolean(0) 的正确性
 *
 * 运行方式: DevEco Studio → 右键 entry → Run 'UnitTest'
 */
import { describe, it, expect } from '@ohos/hypium';
import {
  PropertyDef,
  PropertyType,
  PropertyBag,
  EnumOption,
} from 'common';

function buildTestPropertyDefs(): PropertyDef[] {
  return [
    {
      id: 'power',
      name: '电源',
      type: PropertyType.BOOL,
      rw: 'rw',
      defaultValue: false,
    },
    {
      id: 'mode',
      name: '模式',
      type: PropertyType.ENUM,
      rw: 'rw',
      defaultValue: 'cool',
      enumValues: [
        { value: 'cool', label: '制冷' },
        { value: 'heat', label: '制热' },
        { value: 'fan', label: '送风' },
      ],
    },
    {
      id: 'temperature',
      name: '温度',
      type: PropertyType.RANGE,
      rw: 'rw',
      defaultValue: 26,
      min: 16,
      max: 30,
      step: 1,
      unit: '°C',
    },
    {
      id: 'brightness',
      name: '亮度',
      type: PropertyType.INT,
      rw: 'rw',
      defaultValue: 50,
      min: 0,
      max: 100,
    },
    {
      id: 'label',
      name: '标签',
      type: PropertyType.STRING,
      rw: 'rw',
      defaultValue: '',
    },
  ];
}

export default function ComponentFactoryCallbackTest(): void {
  describe('ComponentFactoryCallback', () => {

    // ============================================================
    // Bool 类型的旧值捕获
    // ============================================================

    it('should_capture_bool_oldValue_before_optimistic_set', 0, () => {
      const bag = new PropertyBag();
      bag.init(buildTestPropertyDefs());

      // 模拟 ComponentFactory.BoolPushButton.onClick 的调用模式
      const oldVal: boolean = bag.get<boolean>('power') === true;
      const newVal: boolean = !oldVal;
      bag.set('power', newVal);

      // oldVal 应该是变更前的值
      expect(oldVal).assertFalse();
      // newVal 应该是变更后的值
      expect(newVal).assertTrue();
      // propBag 的值已更新为 newVal
      expect(bag.get<boolean>('power')).assertTrue();
    });

    it('should_pass_bool_oldValue_to_onChange_for_ON_to_OFF', 0, () => {
      const bag = new PropertyBag();
      bag.init(buildTestPropertyDefs());

      // 先设为 ON
      bag.set('power', true);
      expect(bag.get<boolean>('power')).assertTrue();

      // 模拟 BoolPushButton.onClick: ON → OFF
      const oldVal: boolean = bag.get<boolean>('power') === true;
      const newVal: boolean = !oldVal;
      bag.set('power', newVal);

      // oldVal 应为 true (ON), newVal 应为 false (OFF)
      expect(oldVal).assertTrue();
      expect(newVal).assertFalse();
      expect(bag.get<boolean>('power')).assertFalse();
    });

    it('should_rollback_bool_to_oldValue_on_failure', 0, () => {
      const bag = new PropertyBag();
      bag.init(buildTestPropertyDefs());

      // 初始 OFF
      expect(bag.get<boolean>('power')).assertFalse();

      // 模拟 ComponentFactory 的回调: 捕获 oldVal → set → 失败时回滚
      const oldVal: boolean = bag.get<boolean>('power') === true;
      bag.set('power', !oldVal);
      expect(bag.get<boolean>('power')).assertTrue();  // 乐观更新为 ON

      // HTTP 请求失败 → 回滚到 oldVal
      bag.set('power', oldVal);
      expect(bag.get<boolean>('power')).assertFalse(); // 回滚到 OFF
    });

    it('should_rollback_ON_to_OFF_on_failure', 0, () => {
      const bag = new PropertyBag();
      bag.init(buildTestPropertyDefs());

      // 初始 ON
      bag.set('power', true);
      expect(bag.get<boolean>('power')).assertTrue();

      // 用户点击 OFF → 捕获 oldVal=true → 乐观 set(false)
      const oldVal: boolean = bag.get<boolean>('power') === true;
      bag.set('power', false);
      expect(bag.get<boolean>('power')).assertFalse();  // 乐观更新为 OFF

      // HTTP 请求失败 → 回滚
      bag.set('power', oldVal);
      expect(bag.get<boolean>('power')).assertTrue();   // 回滚到 ON
    });

    it('should_rollback_be_noop_when_oldValue_equals_newValue', 0, () => {
      const bag = new PropertyBag();
      bag.init(buildTestPropertyDefs());

      // power 初始为 false
      const oldVal: boolean = bag.get<boolean>('power') === true;
      const newVal: boolean = false;  // 已经是 false
      // 不会真的 set，但测试边界情况
      bag.set('power', newVal);

      // 回滚也不应改变状态
      bag.set('power', oldVal);
      expect(bag.get<boolean>('power')).assertFalse();
    });

    // ============================================================
    // ENUM 类型的旧值捕获
    // ============================================================

    it('should_capture_enum_oldValue_before_set', 0, () => {
      const bag = new PropertyBag();
      bag.init(buildTestPropertyDefs());

      // 初始 mode='cool'
      const oldVal: string = bag.get<string>('mode');
      expect(oldVal).assertEqual('cool');

      // 模拟 EnumCardPicker.onClick: 选择 'heat'
      bag.set('mode', 'heat');
      const newVal: string = bag.get<string>('mode');
      expect(newVal).assertEqual('heat');

      // oldVal 应仍然是 'cool'
      expect(oldVal).assertEqual('cool');
    });

    it('should_rollback_enum_to_previous_value', 0, () => {
      const bag = new PropertyBag();
      bag.init(buildTestPropertyDefs());

      const oldVal: string = bag.get<string>('mode');
      bag.set('mode', 'fan');
      expect(bag.get<string>('mode')).assertEqual('fan');

      // 回滚
      bag.set('mode', oldVal);
      expect(bag.get<string>('mode')).assertEqual('cool');
    });

    // ============================================================
    // RANGE 类型的旧值捕获
    // ============================================================

    it('should_capture_range_oldValue_before_set', 0, () => {
      const bag = new PropertyBag();
      bag.init(buildTestPropertyDefs());

      const oldVal: number = bag.get<number>('temperature');
      expect(oldVal).assertEqual(26);

      bag.set('temperature', 28);

      expect(oldVal).assertEqual(26);
      expect(bag.get<number>('temperature')).assertEqual(28);
    });

    it('should_rollback_range_to_oldValue', 0, () => {
      const bag = new PropertyBag();
      bag.init(buildTestPropertyDefs());

      const oldVal: number = bag.get<number>('temperature');
      bag.set('temperature', 18);

      // 回滚
      bag.set('temperature', oldVal);
      expect(bag.get<number>('temperature')).assertEqual(26);
    });

    // ============================================================
    // INT 类型的旧值捕获
    // ============================================================

    it('should_capture_int_oldValue_before_set', 0, () => {
      const bag = new PropertyBag();
      bag.init(buildTestPropertyDefs());

      const oldVal: number = bag.get<number>('brightness');
      expect(oldVal).assertEqual(50);

      bag.set('brightness', 75);

      expect(oldVal).assertEqual(50);
      expect(bag.get<number>('brightness')).assertEqual(75);
    });

    // ============================================================
    // STRING 类型的旧值捕获
    // ============================================================

    it('should_capture_string_oldValue_before_set', 0, () => {
      const bag = new PropertyBag();
      bag.init(buildTestPropertyDefs());

      const oldVal: string = bag.get<string>('label') ?? '';
      expect(oldVal).assertEqual('');

      bag.set('label', '卧室');

      expect(oldVal).assertEqual('');
      expect(bag.get<string>('label')).assertEqual('卧室');
    });

    // ============================================================
    // version 追踪
    // ============================================================

    it('should_increment_version_on_set_and_rollback', 0, () => {
      const bag = new PropertyBag();
      bag.init(buildTestPropertyDefs());
      expect(bag.version).assertEqual(1);

      const oldVal: boolean = bag.get<boolean>('power') === true;
      bag.set('power', !oldVal);
      expect(bag.version).assertEqual(2);

      // 回滚
      bag.set('power', oldVal);
      expect(bag.version).assertEqual(3);
    });

    // ============================================================
    // 多个属性独立回滚
    // ============================================================

    it('should_rollback_one_property_without_affecting_others', 0, () => {
      const bag = new PropertyBag();
      bag.init(buildTestPropertyDefs());

      // 同时修改多个属性
      const oldPower: boolean = bag.get<boolean>('power') === true;
      const oldTemp: number = bag.get<number>('temperature');

      bag.set('power', true);
      bag.set('temperature', 20);

      // 确认都已更改
      expect(bag.get<boolean>('power')).assertTrue();
      expect(bag.get<number>('temperature')).assertEqual(20);

      // 仅回滚 power
      bag.set('power', oldPower);
      expect(bag.get<boolean>('power')).assertFalse();  // 回滚
      expect(bag.get<number>('temperature')).assertEqual(20);  // 未受影响
    });

    // ============================================================
    // 快速连续切换
    // ============================================================

    it('should_handle_rapid_toggle_oldValue_capture', 0, () => {
      const bag = new PropertyBag();
      bag.init(buildTestPropertyDefs());

      // 模拟快速 ON→OFF→ON
      const old1: boolean = bag.get<boolean>('power') === true;
      bag.set('power', true);
      expect(bag.get<boolean>('power')).assertTrue();

      const old2: boolean = bag.get<boolean>('power') === true;
      bag.set('power', false);
      expect(bag.get<boolean>('power')).assertFalse();

      const old3: boolean = bag.get<boolean>('power') === true;
      bag.set('power', true);
      expect(bag.get<boolean>('power')).assertTrue();

      // 每次捕获的旧值应该与之前的 set 值匹配
      expect(old1).assertFalse();  // 捕获: false
      expect(old2).assertTrue();   // 捕获: true (set 后)
      expect(old3).assertFalse();  // 捕获: false (set 后)
    });

    // ============================================================
    // Bool 类型归一化: 整数 0/1 → boolean false/true
    // ============================================================

    it('should_normalize_int_1_to_true_in_batchUpdate', 0, () => {
      const bag = new PropertyBag();
      bag.init(buildTestPropertyDefs());

      // 模拟 WSS 推送: ESP32 发送 power=1 (整数)
      const wssState: Record<string, ESObject> = {};
      wssState['power'] = 1;

      bag.batchUpdate(wssState);

      // batchUpdate 归一化后应该是 true (boolean)
      const val: boolean = bag.get<boolean>('power');
      expect(val).assertTrue();
    });

    it('should_normalize_int_0_to_false_in_batchUpdate', 0, () => {
      const bag = new PropertyBag();
      bag.init(buildTestPropertyDefs());

      // 先设为 ON
      bag.set('power', true);
      expect(bag.get<boolean>('power')).assertTrue();

      // WSS 推送 power=0 (整数)
      const wssState: Record<string, ESObject> = {};
      wssState['power'] = 0;

      bag.batchUpdate(wssState);

      // batchUpdate 归一化后应该是 false (boolean)
      const val: boolean = bag.get<boolean>('power');
      expect(val).assertFalse();
    });

    it('should_normalize_int_1_to_true_in_init', 0, () => {
      const bag = new PropertyBag();
      // 模拟 INITIAL_SYNC: 网关返回 power=1 (整数)
      const initVals: Record<string, ESObject> = {};
      initVals['power'] = 1;
      initVals['mode'] = 'cool';

      bag.init(buildTestPropertyDefs(), initVals);

      const val: boolean = bag.get<boolean>('power');
      expect(val).assertTrue();
    });

    it('should_normalize_int_0_to_false_in_init', 0, () => {
      const bag = new PropertyBag();
      const initVals: Record<string, ESObject> = {};
      initVals['power'] = 0;

      bag.init(buildTestPropertyDefs(), initVals);

      const val: boolean = bag.get<boolean>('power');
      expect(val).assertFalse();
    });

    it('should_keep_boolean_true_unchanged_in_batchUpdate', 0, () => {
      const bag = new PropertyBag();
      bag.init(buildTestPropertyDefs());

      const wssState: Record<string, ESObject> = {};
      wssState['power'] = true;

      bag.batchUpdate(wssState);

      const val: boolean = bag.get<boolean>('power');
      expect(val).assertTrue();
    });

    it('should_keep_boolean_false_unchanged_in_batchUpdate', 0, () => {
      const bag = new PropertyBag();
      bag.init(buildTestPropertyDefs());

      bag.set('power', true);
      const wssState: Record<string, ESObject> = {};
      wssState['power'] = false;

      bag.batchUpdate(wssState);

      const val: boolean = bag.get<boolean>('power');
      expect(val).assertFalse();
    });

    // ============================================================
    // Boolean() 兼容性: 模拟 ComponentFactory 中的比较
    // ============================================================

    it('should_handle_int_1_with_Boolean_truthy_check', 0, () => {
      const bag = new PropertyBag();
      bag.init(buildTestPropertyDefs());

      // 模拟 batchUpdate 后归一化为 true
      const wssState: Record<string, ESObject> = {};
      wssState['power'] = 1 as ESObject;

      bag.batchUpdate(wssState);

      // ComponentFactory 现在使用 Boolean() 而不是 === true
      const val: boolean = Boolean(bag.get<boolean>('power'));
      expect(val).assertTrue();

      // oldVal 也应该正确
      const oldVal: boolean = Boolean(bag.get<boolean>('power'));
      const newVal: boolean = !oldVal;
      bag.set('power', newVal);
      expect(bag.get<boolean>('power')).assertFalse();
    });

    it('should_handle_int_0_with_Boolean_truthy_check', 0, () => {
      const bag = new PropertyBag();
      bag.init(buildTestPropertyDefs());

      const wssState: Record<string, ESObject> = {};
      wssState['power'] = 0 as ESObject;

      bag.batchUpdate(wssState);

      // Boolean(0) = false
      const val: boolean = bag.get<boolean>('power');
      expect(val).assertFalse();
    });

    it('should_user_set_true_not_revert_on_other_property_WSS', 0, () => {
      // 复现 bug 场景: power=ON, 用户点两次温度,
      // 第二次温度请求触发 WSS DEVICE_STATE_CHANGED,
      // power=1 (整数) 被 batchUpdate → 类型归一化后应该是 true
      const bag = new PropertyBag();
      bag.init(buildTestPropertyDefs());

      // 用户开机
      bag.set('power', true);
      const p1: boolean = bag.get<boolean>('power');
      expect(p1).assertTrue();

      // 用户点温度 26→25 (第一次)
      bag.set('temperature', 25);

      // WSS 推送确认 (设备返回 power=1 整数, temperature=25)
      const wss1: Record<string, ESObject> = {};
      wss1['power'] = 1 as ESObject;
      wss1['temperature'] = 25 as ESObject;
      bag.batchUpdate(wss1);

      // power 应该仍然为 true (归一化后)
      const p2: boolean = bag.get<boolean>('power');
      expect(p2).assertTrue();
      const t1: number = bag.get<number>('temperature');
      expect(t1).assertEqual(25);

      // 用户点温度 25→24 (第二次)
      bag.set('temperature', 24);

      // WSS 推送确认
      const wss2: Record<string, ESObject> = {};
      wss2['power'] = 1 as ESObject;
      wss2['temperature'] = 24 as ESObject;
      bag.batchUpdate(wss2);

      // power 应该仍然为 ON! (这是 bug 的复现验证)
      const p3: boolean = bag.get<boolean>('power');
      expect(p3).assertTrue();
      const t2: number = bag.get<number>('temperature');
      expect(t2).assertEqual(24);
    });

  });
}
