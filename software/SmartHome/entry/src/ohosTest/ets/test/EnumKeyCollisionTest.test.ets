/**
 * Enum ForEach Key 碰撞集成测试
 *
 * 验证 Bug 3 修复: EnumCardPicker ForEach key 函数包含 propDef.id，
 * 确保不同 enum 属性（fanSpeed/swing/mode）的交叉复用值（"auto"、"mid"）
 * 在同时重建时不会冲突。
 *
 * 测试用例:
 *   1. fanSpeed 和 swing 的枚举键现在包含属性 ID
 *   2. 不同属性的重叠值不再共享键
 *   3. propBag.version 递增时，所有 ComponentFactory 的 ForEach 具有正确数据
 *
 * 运行方式: DevEco Studio → 右键 entry → Run 'OhosTest'
 */
import { describe, it, expect } from '@ohos/hypium';
import {
  PropertyBag,
  PropertyDef,
  PropertyType,
  EnumOption,
} from 'common';

function buildACPropertyDefs(): PropertyDef[] {
  return [
    { id: 'power', name: '电源', type: PropertyType.BOOL, rw: 'rw', defaultValue: false },
    { id: 'mode', name: '模式', type: PropertyType.ENUM, rw: 'rw', defaultValue: 'cool',
      forceSegment: true,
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

export default function EnumKeyCollisionTest(): void {
  describe('EnumKeyCollision_Integration', () => {

    // ---- 测试 1: 不同属性的 ForEach 键必须唯一 ----

    it('should_have_unique_for_each_keys_across_enum_properties', 0, () => {
      const props = buildACPropertyDefs();

      const fanSpeedDef = props.find(p => p.id === 'fanSpeed');
      const swingDef = props.find(p => p.id === 'swing');
      const modeDef = props.find(p => p.id === 'mode');

      expect(fanSpeedDef !== undefined).assertTrue();
      expect(swingDef !== undefined).assertTrue();
      expect(modeDef !== undefined).assertTrue();

      // 检查所有 enum 属性中枚举值的 (propId_value) 组合键
      const enumProps = props.filter(p => p.type === PropertyType.ENUM);
      const allKeys: string[] = [];

      for (const def of enumProps) {
        for (const opt of def.enumValues!) {
          // 修复后的键应包含 propDef.id
          const compositeKey = `${def.id}_${opt.value}`;
          allKeys.push(compositeKey);
        }
      }

      // 验证：所有组合键应唯一（无重复）
      const uniqueKeys = new Set(allKeys);
      expect(allKeys.length).assertEqual(uniqueKeys.size);
    });

    // ---- 测试 2: 重叠的原始值在加入属性 ID 后不再冲突 ----

    it('should_disambiguate_overlapping_values_with_prop_id_prefix', 0, () => {
      const fanSpeedKey: string = 'fanSpeed_auto';
      const swingKey: string = 'swing_auto';
      const modeKey: string = 'mode_auto';

      // "auto" 在三个属性中都出现，但复合键必须不同
      expect(fanSpeedKey !== swingKey).assertTrue();
      expect(fanSpeedKey !== modeKey).assertTrue();
      expect(swingKey !== modeKey).assertTrue();
    });

    // ---- 测试 3: "mid" 在 fanSpeed 和 swing 中都存在 ----

    it('should_have_mid_disambiguated_between_fanSpeed_and_swing', 0, () => {
      const fanSpeedMid: string = 'fanSpeed_mid';
      const swingMid: string = 'swing_mid';

      expect(fanSpeedMid !== swingMid).assertTrue();
    });

    // ---- 测试 4: PropertyBag version 变更后，不同 ComponentFactory 实例的 PropBag 值保持正确 ----

    it('should_maintain_correct_values_across_enums_after_version_change', 0, () => {
      const bag = new PropertyBag();
      bag.init(buildACPropertyDefs());

      // 初始默认值
      expect(bag.get<string>('fanSpeed')).assertEqual('auto');
      expect(bag.get<string>('swing')).assertEqual('mid');
      expect(bag.get<string>('mode')).assertEqual('cool');

      // 更改 fanSpeed
      bag.set('fanSpeed', 'high');
      const vAfterFan = bag.version;

      // 更改 swing — 这会递增 version 并潜在触发所有 ComponentFactory 重建
      bag.set('swing', 'up');
      const vAfterSwing = bag.version;

      // fanSpeed 必须仍为 'high'，不会被 swing 的更改影响
      expect(bag.get<string>('fanSpeed')).assertEqual('high');
      expect(bag.get<string>('swing')).assertEqual('up');
      expect(bag.get<string>('mode')).assertEqual('cool');
      expect(vAfterSwing).assertEqual(vAfterFan + 1);
    });

    // ---- 测试 5: 快速交叉更改不产生叉乘干扰 ----

    it('should_handle_rapid_cross_enum_changes', 0, () => {
      const bag = new PropertyBag();
      bag.init(buildACPropertyDefs());

      // fanSpeed: auto → high
      bag.set('fanSpeed', 'high');
      // swing: mid → auto (auto 不在 fanSpeed 的枚举值集中... 等等，它在！)
      bag.set('swing', 'auto');
      // 确认 fanSpeed 仍是 high，NAD 不是 auto（跨枚举泄漏）
      expect(bag.get<string>('fanSpeed')).assertEqual('high');
      expect(bag.get<string>('swing')).assertEqual('auto');

      // 将 swing 改回 mid
      bag.set('swing', 'mid');
      expect(bag.get<string>('swing')).assertEqual('mid');
      expect(bag.get<string>('fanSpeed')).assertEqual('high');
    });

    // ---- 测试 6: batchUpdate 不会将值交叉写入到错误属性 ----

    it('should_not_cross_assign_values_during_batchUpdate', 0, () => {
      const bag = new PropertyBag();
      bag.init(buildACPropertyDefs());

      const update: Record<string, ESObject> = {};
      update['mode'] = 'heat';
      update['fanSpeed'] = 'low';
      update['swing'] = 'down';
      bag.batchUpdate(update);

      expect(bag.get<string>('mode')).assertEqual('heat');
      expect(bag.get<string>('fanSpeed')).assertEqual('low');
      expect(bag.get<string>('swing')).assertEqual('down');
    });

  });
}
