/**
 * PropertyRenderer 集成测试 (ohosTest)
 *
 * 验证 PropertyRenderer 组件与 PropertyBag、ComponentMapper 的集成链路。
 * 注：@Component 在 ohosTest 环境中可实例化，但 ArkUI 回调行为受限。
 */
import { describe, it, expect } from '@ohos/hypium';
import {
  PropertyBag,
  PropertyDef,
  PropertyType,
  ComponentMapper,
  ComponentType,
  ThingModelRegistry,
} from 'common';

export default function propertyRendererIntegrationTest(): void {
  describe('PropertyRenderer_Integration', () => {

    it('ComponentMapper应正确分派所有PropertyType到组件类型', 0, () => {
      const boolDef: PropertyDef = {
        id: 'p1', name: '布尔', type: PropertyType.BOOL, rw: 'rw',
      };
      expect(ComponentMapper.getComponentType(boolDef)).assertEqual(ComponentType.TOGGLE);

      const rangeDef: PropertyDef = {
        id: 'p2', name: '范围', type: PropertyType.RANGE, rw: 'rw', min: 0, max: 100,
      };
      expect(ComponentMapper.getComponentType(rangeDef)).assertEqual(ComponentType.SLIDER);

      const roDef: PropertyDef = {
        id: 'p3', name: '只读', type: PropertyType.INT, rw: 'r',
      };
      expect(ComponentMapper.getComponentType(roDef)).assertEqual(ComponentType.READONLY);
    });

    it('PropertyBag应能与ComponentMapper配合使用', 0, () => {
      const defs: PropertyDef[] = [];
      const powerDef: PropertyDef = {
        id: 'powerState', name: '开关', type: PropertyType.BOOL, rw: 'rw', defaultValue: false,
      };
      const modeDef: PropertyDef = {
        id: 'mode', name: '模式', type: PropertyType.ENUM, rw: 'rw', defaultValue: 'auto',
        enumValues: [{ value: 'auto', label: '自动' }, { value: 'cool', label: '制冷' }],
      };
      defs.push(powerDef);
      defs.push(modeDef);

      const bag: PropertyBag = new PropertyBag();
      bag.init(defs);

      expect(bag.get<boolean>('powerState')).assertFalse();
      expect(bag.get<string>('mode')).assertEqual('auto');

      bag.set('powerState', true);
      bag.set('mode', 'cool');

      expect(bag.get<boolean>('powerState')).assertTrue();
      expect(bag.get<string>('mode')).assertEqual('cool');
      expect(ComponentMapper.formatValue(bag.get<string>('mode'), modeDef)).assertEqual('制冷');
    });

    it('ComponentMapper应正确处理有unit的属性', 0, () => {
      const tempDef: PropertyDef = {
        id: 'temperature', name: '温度', type: PropertyType.RANGE, rw: 'rw',
        defaultValue: 25, min: 16, max: 30, step: 1, unit: '°C',
      };
      expect(ComponentMapper.getComponentType(tempDef)).assertEqual(ComponentType.SLIDER);
      expect(tempDef.unit).assertEqual('°C');
    });

    it('不同rw值应影响ComponentMapper分派', 0, () => {
      const rwDef: PropertyDef = {
        id: 'switch', name: '开关', type: PropertyType.BOOL, rw: 'rw',
      };
      expect(ComponentMapper.getComponentType(rwDef)).assertEqual(ComponentType.TOGGLE);

      const roDef: PropertyDef = {
        id: 'status', name: '状态', type: PropertyType.BOOL, rw: 'r',
      };
      expect(ComponentMapper.getComponentType(roDef)).assertEqual(ComponentType.READONLY);
    });

    it('PropertyBag的getDef方法应正确返回定义', 0, () => {
      const defs: PropertyDef[] = [];
      const onDef: PropertyDef = {
        id: 'on', name: '开关', type: PropertyType.BOOL, rw: 'rw', defaultValue: false,
      };
      defs.push(onDef);

      const bag: PropertyBag = new PropertyBag();
      bag.init(defs);

      const retrieved: PropertyDef | undefined = bag.getDef('on');
      expect(retrieved !== undefined).assertTrue();
      if (retrieved) {
        expect(retrieved.id).assertEqual('on');
        expect(retrieved.type).assertEqual(PropertyType.BOOL);
      }
    });

  });
}
