/**
 * ComponentMapper 单元测试
 *
 * 验证组件映射器的纯逻辑核心:
 *   1. getComponentType() → 6 种 PropertyType + 只读属性的组件类型映射
 *   2. shouldUseSegment() → 分段按钮 vs Select 的判断逻辑
 *   3. formatValue() → 枚举→中文、布尔→开/关、null/undefined→"--"
 *   4. getDisplayColor() → 温度/湿度特殊颜色逻辑
 */
import { describe, it, expect } from '@ohos/hypium';
import {
  ComponentMapper,
  ComponentType,
  PropertyDef,
  PropertyType,
  PropertyRW,
  EnumOption,
} from 'common';

// ============================================================
// 构造辅助函数 —— 每个函数返回完整的 PropertyDef，避免展开运算符和未类型化对象字面量
// ============================================================

function makeBoolProp(rw: PropertyRW): PropertyDef {
  const def: PropertyDef = {
    id: 'testProp',
    name: '测试属性',
    type: PropertyType.BOOL,
    rw: rw,
  } as PropertyDef;
  return def;
}

function makeEnumProp(rw: PropertyRW, enumCount: number): PropertyDef {
  const options: EnumOption[] = [];
  const labels: string[] = ['制冷', '制热', '送风', '除湿', '自动'];
  for (let i: number = 0; i < enumCount; i++) {
    const opt: EnumOption = { value: `val_${i}`, label: labels[i % labels.length] };
    options.push(opt);
  }
  const def: PropertyDef = {
    id: 'testProp',
    name: '测试属性',
    type: PropertyType.ENUM,
    rw: rw,
    enumValues: options,
  } as PropertyDef;
  return def;
}

function makeEnumPropNoValues(rw: PropertyRW): PropertyDef {
  const def: PropertyDef = {
    id: 'testProp',
    name: '测试属性',
    type: PropertyType.ENUM,
    rw: rw,
  } as PropertyDef;
  return def;
}

function makeEnumPropEmptyValues(rw: PropertyRW): PropertyDef {
  const empty: EnumOption[] = [];
  const def: PropertyDef = {
    id: 'testProp',
    name: '测试属性',
    type: PropertyType.ENUM,
    rw: rw,
    enumValues: empty,
  } as PropertyDef;
  return def;
}

function makeRangeProp(rw: PropertyRW): PropertyDef {
  const def: PropertyDef = {
    id: 'testProp',
    name: '测试属性',
    type: PropertyType.RANGE,
    rw: rw,
  } as PropertyDef;
  return def;
}

function makeIntProp(rw: PropertyRW): PropertyDef {
  const def: PropertyDef = {
    id: 'testProp',
    name: '测试属性',
    type: PropertyType.INT,
    rw: rw,
  } as PropertyDef;
  return def;
}

function makeFloatProp(rw: PropertyRW): PropertyDef {
  const def: PropertyDef = {
    id: 'testProp',
    name: '测试属性',
    type: PropertyType.FLOAT,
    rw: rw,
  } as PropertyDef;
  return def;
}

function makeStringProp(rw: PropertyRW): PropertyDef {
  const def: PropertyDef = {
    id: 'testProp',
    name: '测试属性',
    type: PropertyType.STRING,
    rw: rw,
  } as PropertyDef;
  return def;
}

/** 构造指定数量的 enumValues（独立函数，供 shouldUseSegment 使用） */
function makeEnumList(count: number): EnumOption[] {
  const values: EnumOption[] = [];
  const labels: string[] = ['制冷', '制热', '送风', '除湿', '自动'];
  for (let i: number = 0; i < count; i++) {
    const opt: EnumOption = { value: `val_${i}`, label: labels[i % labels.length] };
    values.push(opt);
  }
  return values;
}

/** 构造指定标签的 enumValues（供 formatValue 枚举测试使用） */
function makeEnumList3(): EnumOption[] {
  const opt0: EnumOption = { value: 'val_0', label: '制冷' };
  const opt1: EnumOption = { value: 'val_1', label: '制热' };
  const opt2: EnumOption = { value: 'val_2', label: '送风' };
  const values: EnumOption[] = [opt0, opt1, opt2];
  return values;
}

function makeEnumList2(): EnumOption[] {
  const opt0: EnumOption = { value: 'val_0', label: '制冷' };
  const opt1: EnumOption = { value: 'val_1', label: '制热' };
  const values: EnumOption[] = [opt0, opt1];
  return values;
}

export default function ComponentMapperTest(): void {
  describe('ComponentMapper.getComponentType', () => {

    it('should_return_TOGGLE_for_bool_rw', 0, () => {
      const def: PropertyDef = makeBoolProp('rw');
      const result: ComponentType = ComponentMapper.getComponentType(def);
      expect(result).assertEqual(ComponentType.TOGGLE);
    });

    it('should_return_SEGMENT_for_enum_with_2_options', 0, () => {
      const def: PropertyDef = makeEnumProp('rw', 2);
      const result: ComponentType = ComponentMapper.getComponentType(def);
      expect(result).assertEqual(ComponentType.SEGMENT);
    });

    it('should_return_SEGMENT_for_enum_with_3_options', 0, () => {
      const def: PropertyDef = makeEnumProp('rw', 3);
      const result: ComponentType = ComponentMapper.getComponentType(def);
      expect(result).assertEqual(ComponentType.SEGMENT);
    });

    it('should_return_SELECT_for_enum_with_4_options', 0, () => {
      const def: PropertyDef = makeEnumProp('rw', 4);
      const result: ComponentType = ComponentMapper.getComponentType(def);
      expect(result).assertEqual(ComponentType.SELECT);
    });

    it('should_return_SELECT_for_enum_with_5_options', 0, () => {
      const def: PropertyDef = makeEnumProp('rw', 5);
      const result: ComponentType = ComponentMapper.getComponentType(def);
      expect(result).assertEqual(ComponentType.SELECT);
    });

    it('should_return_SEGMENT_for_enum_with_5_options_and_forceSegment', 0, () => {
      const options: EnumOption[] = [];
      const labels: string[] = ['制冷', '制热', '送风', '除湿', '自动'];
      for (let i: number = 0; i < 5; i++) {
        const opt: EnumOption = { value: `val_${i}`, label: labels[i % labels.length] };
        options.push(opt);
      }
      const def: PropertyDef = {
        id: 'testProp',
        name: '测试属性',
        type: PropertyType.ENUM,
        rw: 'rw',
        enumValues: options,
        forceSegment: true,
      } as PropertyDef;
      const result: ComponentType = ComponentMapper.getComponentType(def);
      expect(result).assertEqual(ComponentType.SEGMENT);
    });

    it('should_return_SELECT_for_enum_with_5_options_and_forceSegment_false', 0, () => {
      const options: EnumOption[] = [];
      const labels: string[] = ['制冷', '制热', '送风', '除湿', '自动'];
      for (let i: number = 0; i < 5; i++) {
        const opt: EnumOption = { value: `val_${i}`, label: labels[i % labels.length] };
        options.push(opt);
      }
      const def: PropertyDef = {
        id: 'testProp',
        name: '测试属性',
        type: PropertyType.ENUM,
        rw: 'rw',
        enumValues: options,
        forceSegment: false,
      } as PropertyDef;
      const result: ComponentType = ComponentMapper.getComponentType(def);
      expect(result).assertEqual(ComponentType.SELECT);
    });

    it('should_return_SELECT_for_enum_no_enumValues', 0, () => {
      const def: PropertyDef = makeEnumPropNoValues('rw');
      const result: ComponentType = ComponentMapper.getComponentType(def);
      expect(result).assertEqual(ComponentType.SELECT);
    });

    it('should_return_SELECT_for_enum_empty_enumValues', 0, () => {
      const def: PropertyDef = makeEnumPropEmptyValues('rw');
      const result: ComponentType = ComponentMapper.getComponentType(def);
      expect(result).assertEqual(ComponentType.SELECT);
    });

    it('should_return_SLIDER_for_range', 0, () => {
      const def: PropertyDef = makeRangeProp('rw');
      const result: ComponentType = ComponentMapper.getComponentType(def);
      expect(result).assertEqual(ComponentType.SLIDER);
    });

    it('should_return_STEPPER_for_int', 0, () => {
      const def: PropertyDef = makeIntProp('rw');
      const result: ComponentType = ComponentMapper.getComponentType(def);
      expect(result).assertEqual(ComponentType.STEPPER);
    });

    it('should_return_TEXT_INPUT_for_float', 0, () => {
      const def: PropertyDef = makeFloatProp('rw');
      const result: ComponentType = ComponentMapper.getComponentType(def);
      expect(result).assertEqual(ComponentType.TEXT_INPUT);
    });

    it('should_return_TEXT_INPUT_for_string', 0, () => {
      const def: PropertyDef = makeStringProp('rw');
      const result: ComponentType = ComponentMapper.getComponentType(def);
      expect(result).assertEqual(ComponentType.TEXT_INPUT);
    });

    it('should_return_READONLY_for_r_permission', 0, () => {
      const def: PropertyDef = makeBoolProp('r');
      const result: ComponentType = ComponentMapper.getComponentType(def);
      expect(result).assertEqual(ComponentType.READONLY);
    });

    it('should_return_READONLY_for_range_r', 0, () => {
      const def: PropertyDef = makeRangeProp('r');
      const result: ComponentType = ComponentMapper.getComponentType(def);
      expect(result).assertEqual(ComponentType.READONLY);
    });

    it('should_return_READONLY_for_enum_r', 0, () => {
      const def: PropertyDef = makeEnumProp('r', 2);
      const result: ComponentType = ComponentMapper.getComponentType(def);
      expect(result).assertEqual(ComponentType.READONLY);
    });
  });

  describe('ComponentMapper.shouldUseSegment', () => {

    it('should_return_true_for_2_options', 0, () => {
      expect(ComponentMapper.shouldUseSegment(makeEnumList(2))).assertTrue();
    });

    it('should_return_true_for_3_options', 0, () => {
      expect(ComponentMapper.shouldUseSegment(makeEnumList(3))).assertTrue();
    });

    it('should_return_false_for_4_options', 0, () => {
      expect(ComponentMapper.shouldUseSegment(makeEnumList(4))).assertFalse();
    });

    it('should_return_false_for_undefined', 0, () => {
      expect(ComponentMapper.shouldUseSegment(undefined)).assertFalse();
    });

    it('should_return_false_for_empty_array', 0, () => {
      const empty: EnumOption[] = [];
      expect(ComponentMapper.shouldUseSegment(empty)).assertFalse();
    });

    it('should_return_true_for_1_option', 0, () => {
      expect(ComponentMapper.shouldUseSegment(makeEnumList(1))).assertTrue();
    });
  });

  describe('ComponentMapper.formatValue', () => {

    it('should_format_bool_true_to_on', 0, () => {
      const def: PropertyDef = makeBoolProp('rw');
      expect(ComponentMapper.formatValue(true, def)).assertEqual('开');
    });

    it('should_format_bool_false_to_off', 0, () => {
      const def: PropertyDef = makeBoolProp('rw');
      expect(ComponentMapper.formatValue(false, def)).assertEqual('关');
    });

    it('should_format_enum_to_label', 0, () => {
      const options: EnumOption[] = makeEnumList3();
      const def: PropertyDef = {
        id: 'testProp',
        name: '测试属性',
        type: PropertyType.ENUM,
        rw: 'rw',
        enumValues: options,
      } as PropertyDef;
      expect(ComponentMapper.formatValue('val_0', def)).assertEqual('制冷');
      expect(ComponentMapper.formatValue('val_1', def)).assertEqual('制热');
      expect(ComponentMapper.formatValue('val_2', def)).assertEqual('送风');
    });

    it('should_fallback_to_value_string_for_unknown_enum', 0, () => {
      const options: EnumOption[] = makeEnumList2();
      const def: PropertyDef = {
        id: 'testProp',
        name: '测试属性',
        type: PropertyType.ENUM,
        rw: 'rw',
        enumValues: options,
      } as PropertyDef;
      expect(ComponentMapper.formatValue('nonexistent', def)).assertEqual('nonexistent');
    });

    it('should_return_dash_for_null', 0, () => {
      const def: PropertyDef = makeStringProp('rw');
      expect(ComponentMapper.formatValue(null, def)).assertEqual('--');
    });

    it('should_return_dash_for_undefined', 0, () => {
      const def: PropertyDef = makeIntProp('rw');
      expect(ComponentMapper.formatValue(undefined, def)).assertEqual('--');
    });

    it('should_format_number_to_string', 0, () => {
      const def: PropertyDef = makeRangeProp('rw');
      expect(ComponentMapper.formatValue(42, def)).assertEqual('42');
    });

    it('should_format_string_directly', 0, () => {
      const def: PropertyDef = makeStringProp('rw');
      expect(ComponentMapper.formatValue('hello', def)).assertEqual('hello');
    });

    it('should_format_zero_number', 0, () => {
      const def: PropertyDef = makeIntProp('rw');
      expect(ComponentMapper.formatValue(0, def)).assertEqual('0');
    });
  });

  describe('ComponentMapper.getDisplayColor', () => {

    it('should_return_default_gray_for_unknown_prop', 0, () => {
      expect(ComponentMapper.getDisplayColor('unknown', 25)).assertEqual('#333333');
    });

    it('should_return_red_for_high_temperature', 0, () => {
      expect(ComponentMapper.getDisplayColor('temperature', 29)).assertEqual('#FF4444');
      expect(ComponentMapper.getDisplayColor('temperature', 30)).assertEqual('#FF4444');
    });

    it('should_return_blue_for_low_temperature', 0, () => {
      expect(ComponentMapper.getDisplayColor('temperature', 17)).assertEqual('#4488FF');
      expect(ComponentMapper.getDisplayColor('temperature', 0)).assertEqual('#4488FF');
    });

    it('should_return_default_for_normal_temperature', 0, () => {
      expect(ComponentMapper.getDisplayColor('temperature', 26)).assertEqual('#333333');
      expect(ComponentMapper.getDisplayColor('temperature', 18)).assertEqual('#333333');
      expect(ComponentMapper.getDisplayColor('temperature', 28)).assertEqual('#333333');
    });

    it('should_return_red_for_high_humidity', 0, () => {
      expect(ComponentMapper.getDisplayColor('humidity', 81)).assertEqual('#FF4444');
      expect(ComponentMapper.getDisplayColor('humidity', 99)).assertEqual('#FF4444');
    });

    it('should_return_blue_for_low_humidity', 0, () => {
      expect(ComponentMapper.getDisplayColor('humidity', 29)).assertEqual('#4488FF');
      expect(ComponentMapper.getDisplayColor('humidity', 0)).assertEqual('#4488FF');
    });

    it('should_return_default_for_normal_humidity', 0, () => {
      expect(ComponentMapper.getDisplayColor('humidity', 50)).assertEqual('#333333');
      expect(ComponentMapper.getDisplayColor('humidity', 30)).assertEqual('#333333');
      expect(ComponentMapper.getDisplayColor('humidity', 80)).assertEqual('#333333');
    });

    it('should_return_default_for_NaN_value', 0, () => {
      expect(ComponentMapper.getDisplayColor('temperature', 'not_a_number' as ESObject)).assertEqual('#333333');
    });
  });
}
