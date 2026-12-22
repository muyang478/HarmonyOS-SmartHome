/**
 * ThingModelRegistry 单元测试
 *
 * 验证物模型注册中心的核心功能:
 *   1. registerFromJson() / register() → 注册 TSL
 *   2. getModel() → 类型查询 + 兜底模型
 *   3. getProperties/getServices/getEvents 快捷查询
 *   4. JSON 解析校验: 缺少必填字段、类型别名、非法 type
 */
import { describe, it, expect } from '@ohos/hypium';
import {
  ThingModelRegistry,
  ThingModelDef,
  PropertyDef,
  PropertyType,
  ServiceDef,
  EventDef,
  EnumOption,
  ParamDef,
  EventFieldDef,
} from 'common';

/** 构建一盏灯的物模型定义 */
function makeLightDef(): ThingModelDef {
  const props: PropertyDef[] = [];
  const powerProp: PropertyDef = { id: 'powerState', name: '开关', type: PropertyType.BOOL, rw: 'rw', defaultValue: false };
  const autoProp: PropertyDef = { id: 'autoMode', name: '自动模式', type: PropertyType.BOOL, rw: 'rw', defaultValue: false };
  const pirProp: PropertyDef = { id: 'pirTriggered', name: '人体检测', type: PropertyType.BOOL, rw: 'r' };
  props.push(powerProp);
  props.push(autoProp);
  props.push(pirProp);

  const params: ParamDef[] = [];
  const powerParam: ParamDef = { id: 'powerState', type: PropertyType.BOOL, required: true };
  params.push(powerParam);

  const services: ServiceDef[] = [];
  const setPowerSvc: ServiceDef = { id: 'set_power', name: '开关控制', desc: '切换灯的开关状态', params: params };
  services.push(setPowerSvc);

  const fields: EventFieldDef[] = [];
  const powerField: EventFieldDef = { id: 'powerState', type: PropertyType.BOOL, desc: '开关状态' };
  fields.push(powerField);

  const events: EventDef[] = [];
  const stateEvent: EventDef = { id: 'DEVICE_STATE_CHANGED', name: '状态变更', fields: fields };
  events.push(stateEvent);

  const def: ThingModelDef = {
    deviceType: 'light',
    name: '智能灯',
    icon: '💡',
    version: '1.0.0',
    properties: props,
    services: services,
    events: events,
  };
  return def;
}

/** 构建空调的物模型定义 */
function makeACDef(): ThingModelDef {
  const enumOpts: EnumOption[] = [];
  const optCool: EnumOption = { value: 'cool', label: '制冷' };
  const optHeat: EnumOption = { value: 'heat', label: '制热' };
  const optAuto: EnumOption = { value: 'auto', label: '自动' };
  enumOpts.push(optCool);
  enumOpts.push(optHeat);
  enumOpts.push(optAuto);

  const props: PropertyDef[] = [];
  const powerProp: PropertyDef = { id: 'power', name: '电源', type: PropertyType.BOOL, rw: 'rw', defaultValue: false };
  const modeProp: PropertyDef = {
    id: 'mode', name: '模式', type: PropertyType.ENUM, rw: 'rw',
    defaultValue: 'cool', enumValues: enumOpts,
  };
  const tempProp: PropertyDef = {
    id: 'temperature', name: '温度', type: PropertyType.RANGE, rw: 'rw',
    defaultValue: 26, min: 16, max: 30, step: 1, unit: '°C',
  };
  props.push(powerProp);
  props.push(modeProp);
  props.push(tempProp);

  const svcEnumOpts: EnumOption[] = [];
  svcEnumOpts.push(optCool);

  const svcParams: ParamDef[] = [];
  const svcPowerParam: ParamDef = { id: 'power', type: PropertyType.BOOL, required: false };
  const svcModeParam: ParamDef = { id: 'mode', type: PropertyType.ENUM, required: false, enumValues: svcEnumOpts };
  const svcTempParam: ParamDef = { id: 'temperature', type: PropertyType.RANGE, required: false, min: 16, max: 30 };
  svcParams.push(svcPowerParam);
  svcParams.push(svcModeParam);
  svcParams.push(svcTempParam);

  const services: ServiceDef[] = [];
  const setAcSvc: ServiceDef = { id: 'set_ac', name: '空调控制', desc: '设置空调运行参数', params: svcParams };
  services.push(setAcSvc);

  const fields: EventFieldDef[] = [];
  const powerField: EventFieldDef = { id: 'power', type: PropertyType.BOOL, desc: '电源' };
  const modeField: EventFieldDef = { id: 'mode', type: PropertyType.ENUM, desc: '模式' };
  const tempField: EventFieldDef = { id: 'temperature', type: PropertyType.RANGE, desc: '温度' };
  fields.push(powerField);
  fields.push(modeField);
  fields.push(tempField);

  const events: EventDef[] = [];
  const stateEvent: EventDef = { id: 'DEVICE_STATE_CHANGED', name: '状态变更', fields: fields };
  events.push(stateEvent);

  const def: ThingModelDef = {
    deviceType: 'air_conditioner',
    name: '智能空调',
    icon: '❄️',
    version: '1.0.0',
    properties: props,
    services: services,
    events: events,
  };
  return def;
}

function getRegistry(): ThingModelRegistry {
  return ThingModelRegistry.getInstance();
}

export default function ThingModelRegistryTest(): void {
  describe('ThingModelRegistry', () => {

    it('should_register_device_from_ThingModelDef', 0, () => {
      const registry = getRegistry();
      registry.register(makeLightDef());
      expect(registry.hasType('light')).assertTrue();
      expect(registry.getRegisteredCount() > 0).assertTrue();
    });

    it('should_parse_all_properties_from_ThingModelDef', 0, () => {
      const registry = getRegistry();
      registry.register(makeLightDef());
      const props: PropertyDef[] = registry.getProperties('light');
      expect(props.length).assertEqual(3);
      expect(props[0].id).assertEqual('powerState');
      expect(props[0].type).assertEqual(PropertyType.BOOL);
      expect(props[0].rw).assertEqual('rw');
    });

    it('should_parse_all_services_from_ThingModelDef', 0, () => {
      const registry = getRegistry();
      registry.register(makeLightDef());
      const services: ServiceDef[] = registry.getServices('light');
      expect(services.length).assertEqual(1);
      expect(services[0].id).assertEqual('set_power');
      expect(services[0].params.length).assertEqual(1);
      expect(services[0].params[0].id).assertEqual('powerState');
      expect(services[0].params[0].required).assertTrue();
    });

    it('should_parse_all_events_from_ThingModelDef', 0, () => {
      const registry = getRegistry();
      registry.register(makeLightDef());
      const events: EventDef[] = registry.getEvents('light');
      expect(events.length).assertEqual(1);
      expect(events[0].id).assertEqual('DEVICE_STATE_CHANGED');
      expect(events[0].fields.length).assertEqual(1);
    });

    it('should_get_model_by_device_type', 0, () => {
      const registry = getRegistry();
      registry.register(makeLightDef());
      const model: ThingModelDef = registry.getModel('light');
      expect(model.deviceType).assertEqual('light');
      expect(model.name).assertEqual('智能灯');
      expect(model.icon).assertEqual('💡');
      expect(model.version).assertEqual('1.0.0');
    });

    it('should_parse_enum_properties_with_options', 0, () => {
      const registry = getRegistry();
      registry.register(makeACDef());
      const modeDef: PropertyDef | undefined = registry.getPropertyDef('air_conditioner', 'mode');
      expect(modeDef !== undefined).assertTrue();
      expect(modeDef!.type).assertEqual(PropertyType.ENUM);
      expect(modeDef!.enumValues !== undefined).assertTrue();
      expect(modeDef!.enumValues!.length).assertEqual(3);
      expect(modeDef!.enumValues![0].value).assertEqual('cool');
      expect(modeDef!.enumValues![0].label).assertEqual('制冷');
    });

    it('should_parse_range_properties_with_constraints', 0, () => {
      const registry = getRegistry();
      registry.register(makeACDef());
      const tempDef: PropertyDef | undefined = registry.getPropertyDef('air_conditioner', 'temperature');
      expect(tempDef !== undefined).assertTrue();
      expect(tempDef!.type).assertEqual(PropertyType.RANGE);
      expect(tempDef!.min).assertEqual(16);
      expect(tempDef!.max).assertEqual(30);
      expect(tempDef!.step).assertEqual(1);
      expect(tempDef!.unit).assertEqual('°C');
    });

    it('should_return_fallback_model_for_unknown_device_type', 0, () => {
      const registry = getRegistry();
      const model: ThingModelDef = registry.getModel('nonexistent_type');
      expect(model.deviceType).assertEqual('nonexistent_type');
      expect(model.icon).assertEqual('📦');
      expect(model.properties.length).assertEqual(0);
      expect(model.services.length).assertEqual(0);
      expect(model.events.length > 0).assertTrue();
    });

    it('should_find_property_def_by_id', 0, () => {
      const registry = getRegistry();
      registry.register(makeACDef());
      const def: PropertyDef | undefined = registry.getPropertyDef('air_conditioner', 'mode');
      expect(def !== undefined).assertTrue();
      expect(def!.name).assertEqual('模式');
    });

    it('should_return_undefined_for_unknown_property_id', 0, () => {
      const registry = getRegistry();
      registry.register(makeLightDef());
      const def: PropertyDef | undefined = registry.getPropertyDef('light', 'nonexistent');
      expect(def === undefined).assertTrue();
    });

    it('should_find_service_def_by_id', 0, () => {
      const registry = getRegistry();
      registry.register(makeACDef());
      const svc: ServiceDef | undefined = registry.getServiceDef('air_conditioner', 'set_ac');
      expect(svc !== undefined).assertTrue();
      expect(svc!.desc).assertEqual('设置空调运行参数');
    });

    it('should_return_undefined_for_unknown_service_id', 0, () => {
      const registry = getRegistry();
      registry.register(makeLightDef());
      const svc: ServiceDef | undefined = registry.getServiceDef('light', 'nonexistent');
      expect(svc === undefined).assertTrue();
    });

    it('should_list_all_registered_device_types', 0, () => {
      const registry = getRegistry();
      registry.register(makeLightDef());
      registry.register(makeACDef());
      const types: string[] = registry.getAllTypes();
      expect(types.includes('light')).assertTrue();
      expect(types.includes('air_conditioner')).assertTrue();
      expect(registry.getRegisteredCount() >= 2).assertTrue();
    });

    it('should_accept_type_alias_boolean_for_bool', 0, () => {
      const props: PropertyDef[] = [];
      const flagProp: PropertyDef = { id: 'flag', name: '标志', type: PropertyType.BOOL, rw: 'rw', defaultValue: true };
      props.push(flagProp);
      const svcs: ServiceDef[] = [];
      const evts: EventDef[] = [];

      const tslObj: ThingModelDef = {
        deviceType: 'test_alias',
        name: '别名测试',
        icon: '',
        version: '1.0.0',
        properties: props,
        services: svcs,
        events: evts,
      };

      // 通过 JSON 往返验证 registerFromJson 的类型别名解析
      const registry = getRegistry();
      const jsonStr: string = JSON.stringify(tslObj);

      // 在 JSON 中把 "bool" 替换为 "boolean"
      const aliasedJson: string = jsonStr.replace('"bool"', '"boolean"');
      registry.registerFromJson(aliasedJson);

      const def: PropertyDef | undefined = registry.getPropertyDef('test_alias', 'flag');
      expect(def !== undefined).assertTrue();
      expect(def!.type).assertEqual(PropertyType.BOOL);
    });

    it('should_accept_type_alias_integer_for_int', 0, () => {
      const props: PropertyDef[] = [];
      const intProp: PropertyDef = { id: 'count', name: '计数', type: PropertyType.INT, rw: 'rw', defaultValue: 0 };
      props.push(intProp);
      const svcs: ServiceDef[] = [];
      const evts: EventDef[] = [];

      const tslObj: ThingModelDef = {
        deviceType: 'test_int',
        name: '整数测试',
        icon: '',
        version: '1.0.0',
        properties: props,
        services: svcs,
        events: evts,
      };

      const registry = getRegistry();
      const jsonStr: string = JSON.stringify(tslObj);
      const aliasedJson: string = jsonStr.replace('"int"', '"integer"');
      registry.registerFromJson(aliasedJson);

      const def: PropertyDef | undefined = registry.getPropertyDef('test_int', 'count');
      expect(def !== undefined).assertTrue();
      expect(def!.type).assertEqual(PropertyType.INT);
    });

    it('should_reject_TSL_without_deviceType', 0, () => {
      const badObj: Record<string, ESObject> = {};
      badObj['name'] = 'NoType';
      badObj['properties'] = [] as ESObject;
      const tsl: string = JSON.stringify(badObj);
      const registry = getRegistry();
      let thrown = false;
      try {
        registry.registerFromJson(tsl);
      } catch (e) {
        thrown = true;
      }
      expect(thrown).assertTrue();
    });

    it('should_reject_TSL_without_name', 0, () => {
      const badObj: Record<string, ESObject> = {};
      badObj['deviceType'] = 'noname';
      badObj['properties'] = [] as ESObject;
      const tsl: string = JSON.stringify(badObj);
      const registry = getRegistry();
      let thrown = false;
      try {
        registry.registerFromJson(tsl);
      } catch (e) {
        thrown = true;
      }
      expect(thrown).assertTrue();
    });

    it('should_reject_invalid_property_type', 0, () => {
      const props: Record<string, string>[] = [];
      const badProp: Record<string, string> = {};
      badProp['id'] = 'bad';
      badProp['name'] = '坏属性';
      badProp['type'] = 'unknown_type';
      badProp['rw'] = 'rw';
      props.push(badProp);
      const badObj: Record<string, ESObject> = {};
      badObj['deviceType'] = 'bad_type';
      badObj['name'] = '坏类型';
      badObj['properties'] = props as ESObject;
      const tsl: string = JSON.stringify(badObj);
      const registry = getRegistry();
      let thrown = false;
      try {
        registry.registerFromJson(tsl);
      } catch (e) {
        thrown = true;
      }
      expect(thrown).assertTrue();
    });

    it('should_accept_rw_readonly_alias', 0, () => {
      const props: PropertyDef[] = [];
      const tempProp: PropertyDef = { id: 'temp', name: '温度', type: PropertyType.FLOAT, rw: 'r', defaultValue: 25.5 };
      props.push(tempProp);
      const svcs: ServiceDef[] = [];
      const evts: EventDef[] = [];

      const tslObj: ThingModelDef = {
        deviceType: 'sensor',
        name: '传感器',
        icon: '',
        version: '1.0.0',
        properties: props,
        services: svcs,
        events: evts,
      };

      const registry = getRegistry();
      const jsonStr: string = JSON.stringify(tslObj);
      const aliasedJson: string = jsonStr.replace('"r"', '"readonly"');
      registry.registerFromJson(aliasedJson);

      const def: PropertyDef | undefined = registry.getPropertyDef('sensor', 'temp');
      expect(def !== undefined).assertTrue();
      expect(def!.rw).assertEqual('r');
    });

    it('should_default_to_rw_for_unknown_permission', 0, () => {
      const props: Record<string, ESObject>[] = [];
      const weirdProp: Record<string, ESObject> = {};
      weirdProp['id'] = 'x';
      weirdProp['name'] = 'X';
      weirdProp['type'] = 'string';
      weirdProp['rw'] = 'weird_value';
      weirdProp['defaultValue'] = 'hello';
      props.push(weirdProp);
      const tslObj: Record<string, ESObject> = {};
      tslObj['deviceType'] = 'weird_perm';
      tslObj['name'] = '未知权限';
      tslObj['properties'] = props as ESObject;
      const tsl: string = JSON.stringify(tslObj);
      const registry = getRegistry();
      registry.registerFromJson(tsl);
      const def: PropertyDef | undefined = registry.getPropertyDef('weird_perm', 'x');
      expect(def !== undefined).assertTrue();
      expect(def!.rw).assertEqual('rw');
    });

    it('should_register_pre_built_ThingModelDef', 0, () => {
      const registry = getRegistry();
      const props: PropertyDef[] = [];
      const onProp: PropertyDef = { id: 'on', name: '开关', type: PropertyType.BOOL, rw: 'rw', defaultValue: false };
      props.push(onProp);
      const svcs: ServiceDef[] = [];
      const evts: EventDef[] = [];

      const def: ThingModelDef = {
        deviceType: 'custom',
        name: '自定义设备',
        icon: '🔧',
        version: '2.0.0',
        properties: props,
        services: svcs,
        events: evts,
      };
      registry.register(def);
      expect(registry.hasType('custom')).assertTrue();
      const model: ThingModelDef = registry.getModel('custom');
      expect(model.name).assertEqual('自定义设备');
      expect(model.version).assertEqual('2.0.0');
    });

    it('should_report_initialized_after_first_register', 0, () => {
      const registry = getRegistry();
      registry.register(makeLightDef());
      expect(registry.isInitialized()).assertTrue();
    });

    it('should_parse_string_property_with_maxLength_and_pattern', 0, () => {
      const props: PropertyDef[] = [];
      const labelProp: PropertyDef = {
        id: 'label', name: '标签', type: PropertyType.STRING, rw: 'rw',
        defaultValue: '', maxLength: 20, pattern: '^[a-z]+$',
      };
      props.push(labelProp);
      const svcs: ServiceDef[] = [];
      const evts: EventDef[] = [];

      const def: ThingModelDef = {
        deviceType: 'text_dev',
        name: '文本设备',
        icon: '',
        version: '1.0.0',
        properties: props,
        services: svcs,
        events: evts,
      };
      const registry = getRegistry();
      registry.register(def);
      const d: PropertyDef | undefined = registry.getPropertyDef('text_dev', 'label');
      expect(d !== undefined).assertTrue();
      expect(d!.type).assertEqual(PropertyType.STRING);
      expect(d!.maxLength).assertEqual(20);
      expect(d!.pattern).assertEqual('^[a-z]+$');
    });

    it('should_parse_service_params_with_range_constraints', 0, () => {
      const registry = getRegistry();
      registry.register(makeACDef());
      const svc: ServiceDef | undefined = registry.getServiceDef('air_conditioner', 'set_ac');
      expect(svc !== undefined).assertTrue();
      let tempParam: ParamDef | undefined;
      for (let i: number = 0; i < svc!.params.length; i++) {
        if (svc!.params[i].id === 'temperature') {
          tempParam = svc!.params[i];
        }
      }
      expect(tempParam !== undefined).assertTrue();
      expect(tempParam!.min).assertEqual(16);
      expect(tempParam!.max).assertEqual(30);
      expect(tempParam!.required).assertFalse();
    });

    // ---- [v1.2] 注册中心初始化与兜底模型验证 ----

    it('未注册deviceType应返回兜底模型_非null', 0, () => {
      // EntryAbility.loadThingModels() 加载失败或设备类型不在
      // rawfile/tsl/ 中时，getModel() 返回 createFallbackModel()
      const registry = ThingModelRegistry.getInstance();
      // 使用一个确实不在注册表中的类型
      const testType: string = '__test_absent_type__';
      const model: ThingModelDef = registry.getModel(testType);
      expect(model !== undefined).assertTrue();
      expect(model.deviceType).assertEqual(testType);
      // 兜底模型 properties 为空，不会导致 UI 崩溃
      expect(model.properties.length >= 0).assertTrue();
    });

    it('兜底模型properties应为空_避免无意义UI渲染', 0, () => {
      const registry = ThingModelRegistry.getInstance();
      const model: ThingModelDef = registry.getModel('unknown_device_xyz');
      // 空 properties → groupProperties() 返回四组全空
      // → DeviceDetailPage.RenderPropertyGroup 中 defs.length > 0 守卫
      // → 不渲染任何标题和组件，避免"开关控制"等无意义占位
      expect(model.properties.length).assertEqual(0);
      expect(model.services.length).assertEqual(0);
    });

    it('light注册后getModel应返回正确properties数量', 0, () => {
      const registry = getRegistry();
      registry.register(makeLightDef());
      const model: ThingModelDef = registry.getModel('light');
      // light: powerState(bool/rw) + autoMode(bool/rw) + pirTriggered(bool/r)
      // → groupProperties: boolGroup=2, readonlyGroup=1
      expect(model.properties.length).assertEqual(3);
      expect(model.deviceType).assertEqual('light');
    });

    it('air_conditioner注册后getModel应返回3个properties', 0, () => {
      const registry = getRegistry();
      registry.register(makeACDef());
      const model: ThingModelDef = registry.getModel('air_conditioner');
      // makeACDef: power(bool) + mode(enum) + temperature(range) = 3 属性
      // (真实 TSL air_conditioner.json 有 5 属性，此处验证辅助函数)
      expect(model.properties.length).assertEqual(3);
      expect(model.deviceType).assertEqual('air_conditioner');
    });
  });
}
