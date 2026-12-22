/**
 * PropertyBag 单元测试
 *
 * 验证属性状态快照的核心功能:
 *   1. init() → 正确从 TSL 定义 + 初始值初始化
 *   2. get() / set() → 读写单个属性值
 *   3. batchUpdate() → 批量合并外部状态
 *   4. buildCommandParams() → 构造 HTTP 控制指令参数
 *   5. toObject() → 导出为纯对象
 *   6. 重置与边界情况
 *
 * 运行方式: DevEco Studio → 右键 entry → Run 'OhosTest'
 */
import { describe, it, expect } from '@ohos/hypium';
import { PropertyBag } from 'common';
import { PropertyDef, PropertyType, EnumOption } from 'common';

function makeStateObj(entries: [string, ESObject][]): Record<string, ESObject> {
  const obj: Record<string, ESObject> = {};
  for (let i: number = 0; i < entries.length; i++) {
    const entry: [string, ESObject] = entries[i];
    obj[entry[0]] = entry[1];
  }
  return obj;
}

function makeLightPropertyDefs(): PropertyDef[] {
  const defs: PropertyDef[] = [];
  const powerDef: PropertyDef = {
    id: 'powerState',
    name: '开关',
    type: PropertyType.BOOL,
    rw: 'rw',
    defaultValue: false,
  };
  const autoDef: PropertyDef = {
    id: 'autoMode',
    name: '自动模式',
    type: PropertyType.BOOL,
    rw: 'rw',
    defaultValue: false,
  };
  const pirDef: PropertyDef = {
    id: 'pirTriggered',
    name: '人体检测',
    type: PropertyType.BOOL,
    rw: 'r',
    defaultValue: false,
  };
  defs.push(powerDef);
  defs.push(autoDef);
  defs.push(pirDef);
  return defs;
}

function makeACPropertyDefs(): PropertyDef[] {
  const defs: PropertyDef[] = [];
  const powerDef: PropertyDef = {
    id: 'power',
    name: '电源',
    type: PropertyType.BOOL,
    rw: 'rw',
    defaultValue: false,
  };
  const modeOptions: EnumOption[] = [];
  const optCool: EnumOption = { value: 'cool', label: '制冷' };
  const optHeat: EnumOption = { value: 'heat', label: '制热' };
  const optAuto: EnumOption = { value: 'auto', label: '自动' };
  modeOptions.push(optCool);
  modeOptions.push(optHeat);
  modeOptions.push(optAuto);
  const modeDef: PropertyDef = {
    id: 'mode',
    name: '模式',
    type: PropertyType.ENUM,
    rw: 'rw',
    defaultValue: 'cool',
    enumValues: modeOptions,
  };
  const tempDef: PropertyDef = {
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
  defs.push(powerDef);
  defs.push(modeDef);
  defs.push(tempDef);
  return defs;
}

export default function PropertyBagTest(): void {
  describe('PropertyBag', () => {

    it('should_init_with_TSL_default_values', 0, () => {
      const bag: PropertyBag = new PropertyBag();
      const defs: PropertyDef[] = makeLightPropertyDefs();
      bag.init(defs);
      expect(bag.get('powerState')).assertEqual(false);
      expect(bag.get('autoMode')).assertEqual(false);
      expect(bag.get('pirTriggered')).assertEqual(false);
      expect(bag.getCount()).assertEqual(3);
    });

    it('should_init_with_initial_values_override_defaults', 0, () => {
      const bag: PropertyBag = new PropertyBag();
      const defs: PropertyDef[] = makeLightPropertyDefs();
      const initialValues: Record<string, ESObject> = makeStateObj([
        ['powerState', true],
        ['autoMode', true],
        ['pirTriggered', true],
      ]);
      bag.init(defs, initialValues);
      expect(bag.get('powerState')).assertEqual(true);
      expect(bag.get('autoMode')).assertEqual(true);
      expect(bag.get('pirTriggered')).assertEqual(true);
    });

    it('should_init_with_partial_initial_values', 0, () => {
      const bag: PropertyBag = new PropertyBag();
      const defs: PropertyDef[] = makeLightPropertyDefs();
      const initialValues: Record<string, ESObject> = makeStateObj([
        ['powerState', true],
      ]);
      bag.init(defs, initialValues);
      expect(bag.get('powerState')).assertEqual(true);
      expect(bag.get('autoMode')).assertEqual(false);
    });

    it('should_set_and_get_property_value', 0, () => {
      const bag: PropertyBag = new PropertyBag();
      bag.init(makeLightPropertyDefs());
      bag.set('powerState', true);
      expect(bag.get('powerState')).assertEqual(true);
      bag.set('powerState', false);
      expect(bag.get('powerState')).assertEqual(false);
    });

    it('should_warn_on_setting_undefined_property', 0, () => {
      const bag: PropertyBag = new PropertyBag();
      bag.init(makeLightPropertyDefs());
      bag.set('nonExistentProp', 123);
      expect(bag.get('nonExistentProp')).assertEqual(undefined);
    });

    it('should_batch_update_from_WSS_push', 0, () => {
      const bag: PropertyBag = new PropertyBag();
      bag.init(makeLightPropertyDefs());
      const updateState: Record<string, ESObject> = makeStateObj([
        ['powerState', true],
        ['autoMode', false],
        ['pirTriggered', true],
      ]);
      bag.batchUpdate(updateState);
      expect(bag.get('powerState')).assertEqual(true);
      expect(bag.get('autoMode')).assertEqual(false);
      expect(bag.get('pirTriggered')).assertEqual(true);
    });

    it('should_ignore_unknown_fields_in_batch_update', 0, () => {
      const bag: PropertyBag = new PropertyBag();
      bag.init(makeLightPropertyDefs());
      const updateState: Record<string, ESObject> = makeStateObj([
        ['powerState', true],
        ['unknownField', 'should_be_ignored'],
      ]);
      bag.batchUpdate(updateState);
      expect(bag.get('powerState')).assertEqual(true);
      expect(bag.hasKey('unknownField')).assertFalse();
    });

    it('should_build_command_params_for_HTTP_request', 0, () => {
      const bag: PropertyBag = new PropertyBag();
      bag.init(makeLightPropertyDefs());
      bag.set('powerState', true);
      bag.set('autoMode', true);
      const changedKeys: string[] = ['powerState', 'autoMode'];
      const params: Record<string, ESObject> = bag.buildCommandParams(changedKeys);
      expect(params['powerState']).assertEqual(true);
      expect(params['autoMode']).assertEqual(true);
    });

    it('should_skip_nonexistent_keys_in_build_command_params', 0, () => {
      const bag: PropertyBag = new PropertyBag();
      bag.init(makeLightPropertyDefs());
      const changedKeys: string[] = ['powerState', 'nonExistent'];
      const params: Record<string, ESObject> = bag.buildCommandParams(changedKeys);
      expect(params['powerState']).assertEqual(false);
      expect(params['nonExistent']).assertEqual(undefined);
    });

    it('should_export_to_plain_object', 0, () => {
      const bag: PropertyBag = new PropertyBag();
      bag.init(makeLightPropertyDefs());
      bag.set('powerState', true);
      bag.set('autoMode', false);
      const obj: Record<string, ESObject> = bag.toObject();
      expect(obj['powerState']).assertEqual(true);
      expect(obj['autoMode']).assertEqual(false);
      expect(obj['pirTriggered']).assertEqual(false);
    });

    it('should_get_property_definition', 0, () => {
      const bag: PropertyBag = new PropertyBag();
      bag.init(makeLightPropertyDefs());
      const def: PropertyDef | undefined = bag.getDef('powerState');
      expect(def !== undefined).assertTrue();
      expect(def!.id).assertEqual('powerState');
      expect(def!.type).assertEqual(PropertyType.BOOL);
      expect(def!.rw).assertEqual('rw');
    });

    it('should_get_all_property_definitions', 0, () => {
      const bag: PropertyBag = new PropertyBag();
      bag.init(makeLightPropertyDefs());
      const allDefs: PropertyDef[] = bag.getAllDefs();
      expect(allDefs.length).assertEqual(3);
    });

    it('should_reset_all_data', 0, () => {
      const bag: PropertyBag = new PropertyBag();
      bag.init(makeLightPropertyDefs());
      expect(bag.getCount()).assertEqual(3);
      bag.reset();
      expect(bag.getCount()).assertEqual(0);
      expect(bag.getAllDefs().length).assertEqual(0);
    });

    it('should_handle_AC_complex_properties', 0, () => {
      const bag: PropertyBag = new PropertyBag();
      bag.init(makeACPropertyDefs());
      expect(bag.get('power')).assertEqual(false);
      expect(bag.get('mode')).assertEqual('cool');
      expect(bag.get('temperature')).assertEqual(26);
      const tempDef: PropertyDef | undefined = bag.getDef('temperature');
      expect(tempDef !== undefined).assertTrue();
      expect(tempDef!.min).assertEqual(16);
      expect(tempDef!.max).assertEqual(30);
      expect(tempDef!.unit).assertEqual('°C');
    });

    it('should_check_property_existence', 0, () => {
      const bag: PropertyBag = new PropertyBag();
      bag.init(makeLightPropertyDefs());
      expect(bag.hasKey('powerState')).assertTrue();
      expect(bag.hasKey('nonExistent')).assertFalse();
    });
  });
}
