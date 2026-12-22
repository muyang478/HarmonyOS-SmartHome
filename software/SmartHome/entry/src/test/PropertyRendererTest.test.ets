/**
 * PropertyRenderer 本地单元测试
 *
 * 验证单属性渲染器的数据/逻辑层:
 *   1. ComponentMapper.getComponentType() 对各类属性的正确分派
 *   2. ComponentMapper.formatValue() 各类型的格式化输出
 *   3. PropertyDef 默认值与字段完整性
 *   4. 只读与可读写属性的组件类型区分
 */
import { describe, it, expect } from '@ohos/hypium';
import {
  PropertyDef,
  PropertyType,
  EnumOption,
  ComponentMapper,
  ComponentType,
} from 'common';

/** 创建基础 PropertyDef */
function makeDef(overrides: Record<string, ESObject>): PropertyDef {
  return {
    id: overrides['id'] as string || 'prop',
    name: overrides['name'] as string || '属性',
    type: overrides['type'] as PropertyType || PropertyType.STRING,
    rw: (overrides['rw'] as 'r' | 'rw') || 'rw',
    defaultValue: overrides['defaultValue'],
  } as PropertyDef;
}

export default function propertyRendererTest(): void {
  describe('PropertyRenderer', () => {

    it('bool类型应映射为TOGGLE', 0, () => {
      const def: PropertyDef = {
        id: 'powerState', name: '开关', type: PropertyType.BOOL, rw: 'rw', defaultValue: false,
      };
      expect(ComponentMapper.getComponentType(def)).assertEqual(ComponentType.TOGGLE);
    });

    it('enum类型≤3应映射为SEGMENT', 0, () => {
      const enumOpts: EnumOption[] = [];
      const opt1: EnumOption = { value: 'a', label: 'A' };
      const opt2: EnumOption = { value: 'b', label: 'B' };
      enumOpts.push(opt1);
      enumOpts.push(opt2);

      const def: PropertyDef = {
        id: 'simple_enum', name: '简单枚举', type: PropertyType.ENUM, rw: 'rw',
        enumValues: enumOpts,
      };
      expect(ComponentMapper.getComponentType(def)).assertEqual(ComponentType.SEGMENT);
    });

    it('enum类型>3应映射为SELECT', 0, () => {
      const enumOpts: EnumOption[] = [];
      for (let i: number = 0; i < 5; i++) {
        const opt: EnumOption = { value: `v${i}`, label: `L${i}` };
        enumOpts.push(opt);
      }

      const def: PropertyDef = {
        id: 'many_enum', name: '多枚举', type: PropertyType.ENUM, rw: 'rw',
        enumValues: enumOpts,
      };
      expect(ComponentMapper.getComponentType(def)).assertEqual(ComponentType.SELECT);
    });

    it('range类型应映射为SLIDER', 0, () => {
      const def: PropertyDef = {
        id: 'temperature', name: '温度', type: PropertyType.RANGE, rw: 'rw',
        defaultValue: 26, min: 16, max: 30, step: 1, unit: '°C',
      };
      expect(ComponentMapper.getComponentType(def)).assertEqual(ComponentType.SLIDER);
    });

    it('int类型应映射为STEPPER', 0, () => {
      const def: PropertyDef = {
        id: 'count', name: '计数', type: PropertyType.INT, rw: 'rw', defaultValue: 0,
      };
      expect(ComponentMapper.getComponentType(def)).assertEqual(ComponentType.STEPPER);
    });

    it('float类型应映射为TEXT_INPUT', 0, () => {
      const def: PropertyDef = {
        id: 'ratio', name: '比率', type: PropertyType.FLOAT, rw: 'rw', defaultValue: 0.5,
      };
      expect(ComponentMapper.getComponentType(def)).assertEqual(ComponentType.TEXT_INPUT);
    });

    it('string类型应映射为TEXT_INPUT', 0, () => {
      const def: PropertyDef = {
        id: 'label', name: '标签', type: PropertyType.STRING, rw: 'rw', defaultValue: '',
      };
      expect(ComponentMapper.getComponentType(def)).assertEqual(ComponentType.TEXT_INPUT);
    });

    it('rw=r只读属性应映射为READONLY', 0, () => {
      const def: PropertyDef = {
        id: 'sensor', name: '传感器', type: PropertyType.FLOAT, rw: 'r', defaultValue: 25.0,
      };
      expect(ComponentMapper.getComponentType(def)).assertEqual(ComponentType.READONLY);
    });

    it('formatValue_bool_true应返回"开"', 0, () => {
      const def: PropertyDef = {
        id: 'power', name: '电源', type: PropertyType.BOOL, rw: 'rw',
      };
      expect(ComponentMapper.formatValue(true, def)).assertEqual('开');
    });

    it('formatValue_bool_false应返回"关"', 0, () => {
      const def: PropertyDef = {
        id: 'power', name: '电源', type: PropertyType.BOOL, rw: 'rw',
      };
      expect(ComponentMapper.formatValue(false, def)).assertEqual('关');
    });

    it('formatValue_enum应返回中文标签', 0, () => {
      const enumOpts: EnumOption[] = [];
      const opt1: EnumOption = { value: 'cool', label: '制冷' };
      const opt2: EnumOption = { value: 'heat', label: '制热' };
      enumOpts.push(opt1);
      enumOpts.push(opt2);

      const def: PropertyDef = {
        id: 'mode', name: '模式', type: PropertyType.ENUM, rw: 'rw', enumValues: enumOpts,
      };
      expect(ComponentMapper.formatValue('cool', def)).assertEqual('制冷');
      expect(ComponentMapper.formatValue('heat', def)).assertEqual('制热');
    });

    it('formatValue_null应返回"--"', 0, () => {
      const def: PropertyDef = {
        id: 'x', name: 'X', type: PropertyType.STRING, rw: 'rw',
      };
      expect(ComponentMapper.formatValue(null, def)).assertEqual('--');
    });

    it('PropertyDef_应有正确的默认值', 0, () => {
      const def: PropertyDef = {
        id: 'prop', name: '属性', type: PropertyType.STRING, rw: 'rw',
      };
      expect(def.id).assertEqual('prop');
      expect(def.name).assertEqual('属性');
      expect(def.type).assertEqual(PropertyType.STRING);
      expect(def.rw).assertEqual('rw');
    });

    it('有unit时formatValue应能正常工作', 0, () => {
      const def: PropertyDef = {
        id: 'temp', name: '温度', type: PropertyType.RANGE, rw: 'rw',
        defaultValue: 25, unit: '°C', min: 0, max: 50,
      };
      expect(ComponentMapper.formatValue(25, def)).assertEqual('25');
      expect(def.unit).assertEqual('°C');
    });

  });
}
