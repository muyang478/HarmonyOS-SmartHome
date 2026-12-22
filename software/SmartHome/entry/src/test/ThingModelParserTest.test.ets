/**
 * ThingModelParser 本地单元测试
 *
 * 验证 TSL JSON 解析器的核心功能:
 *   1. parse() 基础解析 → ThingModelDef
 *   2. 类型别名兼容 (boolean→bool, integer→int, number→float 等)
 *   3. 读写权限别名兼容 (readonly→r, readwrite→rw 等)
 *   4. 必填字段校验与错误处理
 *   5. 约束字段解析 (enumValues, min/max/step/unit, maxLength/pattern)
 *   6. 服务参数与事件字段解析
 */
import { describe, it, expect } from '@ohos/hypium';
import {
  ThingModelParser,
  ThingModelDef,
  PropertyDef,
  PropertyType,
  ServiceDef,
  EventDef,
  EnumOption,
  ParamDef,
} from 'common';

export default function thingModelParserTest(): void {
  describe('ThingModelParser', () => {

    it('should_parse_minimal_valid_TSL', 0, () => {
      const tsl: string = JSON.stringify({
        deviceType: 'minimal',
        name: '最小设备',
      } as ESObject);
      const def: ThingModelDef = ThingModelParser.parse(tsl);
      expect(def.deviceType).assertEqual('minimal');
      expect(def.name).assertEqual('最小设备');
      expect(def.icon).assertEqual('📦');
      expect(def.version).assertEqual('1.0.0');
      expect(def.properties.length).assertEqual(0);
      expect(def.services.length).assertEqual(0);
      expect(def.events.length).assertEqual(0);
    });

    it('should_parse_properties_with_all_types', 0, () => {
      const props: Record<string, ESObject>[] = [];
      const boolProp: Record<string, ESObject> = {};
      boolProp['id'] = 'flag';
      boolProp['name'] = '标志';
      boolProp['type'] = 'bool';
      boolProp['rw'] = 'rw';
      boolProp['defaultValue'] = true;
      props.push(boolProp);
      const enumProp: Record<string, ESObject> = {};
      enumProp['id'] = 'mode';
      enumProp['name'] = '模式';
      enumProp['type'] = 'enum';
      enumProp['rw'] = 'rw';
      props.push(enumProp);
      const rangeProp: Record<string, ESObject> = {};
      rangeProp['id'] = 'temp';
      rangeProp['name'] = '温度';
      rangeProp['type'] = 'range';
      rangeProp['rw'] = 'rw';
      rangeProp['min'] = 16;
      rangeProp['max'] = 30;
      props.push(rangeProp);

      const tslObj: Record<string, ESObject> = {};
      tslObj['deviceType'] = 'multi';
      tslObj['name'] = '多类型设备';
      tslObj['properties'] = props as ESObject;
      const tsl: string = JSON.stringify(tslObj);
      const def: ThingModelDef = ThingModelParser.parse(tsl);
      expect(def.properties.length).assertEqual(3);
      expect(def.properties[0].type).assertEqual(PropertyType.BOOL);
      expect(def.properties[1].type).assertEqual(PropertyType.ENUM);
      expect(def.properties[2].type).assertEqual(PropertyType.RANGE);
    });

    it('should_accept_type_alias_boolean_for_bool', 0, () => {
      const props: Record<string, ESObject>[] = [];
      const flagProp: Record<string, ESObject> = {};
      flagProp['id'] = 'flag';
      flagProp['name'] = '标志';
      flagProp['type'] = 'boolean';
      flagProp['rw'] = 'rw';
      flagProp['defaultValue'] = true;
      props.push(flagProp);
      const tslObj: Record<string, ESObject> = {};
      tslObj['deviceType'] = 'alias_bool';
      tslObj['name'] = '布尔别名';
      tslObj['properties'] = props as ESObject;
      const tsl: string = JSON.stringify(tslObj);
      const def: ThingModelDef = ThingModelParser.parse(tsl);
      expect(def.properties[0].type).assertEqual(PropertyType.BOOL);
    });

    it('should_accept_type_alias_integer_for_int', 0, () => {
      const props: Record<string, ESObject>[] = [];
      const intProp: Record<string, ESObject> = {};
      intProp['id'] = 'count';
      intProp['name'] = '计数';
      intProp['type'] = 'integer';
      intProp['rw'] = 'rw';
      intProp['defaultValue'] = 0;
      props.push(intProp);
      const tslObj: Record<string, ESObject> = {};
      tslObj['deviceType'] = 'alias_int';
      tslObj['name'] = '整数别名';
      tslObj['properties'] = props as ESObject;
      const tsl: string = JSON.stringify(tslObj);
      const def: ThingModelDef = ThingModelParser.parse(tsl);
      expect(def.properties[0].type).assertEqual(PropertyType.INT);
    });

    it('should_accept_type_alias_number_for_float', 0, () => {
      const props: Record<string, ESObject>[] = [];
      const fProp: Record<string, ESObject> = {};
      fProp['id'] = 'value';
      fProp['name'] = '数值';
      fProp['type'] = 'number';
      fProp['rw'] = 'rw';
      props.push(fProp);
      const tslObj: Record<string, ESObject> = {};
      tslObj['deviceType'] = 'alias_float';
      tslObj['name'] = '浮点别名';
      tslObj['properties'] = props as ESObject;
      const tsl: string = JSON.stringify(tslObj);
      const def: ThingModelDef = ThingModelParser.parse(tsl);
      expect(def.properties[0].type).assertEqual(PropertyType.FLOAT);
    });

    it('should_accept_type_alias_text_for_string', 0, () => {
      const props: Record<string, ESObject>[] = [];
      const sProp: Record<string, ESObject> = {};
      sProp['id'] = 'label';
      sProp['name'] = '标签';
      sProp['type'] = 'text';
      sProp['rw'] = 'rw';
      props.push(sProp);
      const tslObj: Record<string, ESObject> = {};
      tslObj['deviceType'] = 'alias_text';
      tslObj['name'] = '文本别名';
      tslObj['properties'] = props as ESObject;
      const tsl: string = JSON.stringify(tslObj);
      const def: ThingModelDef = ThingModelParser.parse(tsl);
      expect(def.properties[0].type).assertEqual(PropertyType.STRING);
    });

    it('should_accept_type_alias_select_for_enum', 0, () => {
      const propObj: Record<string, ESObject> = {};
      propObj['id'] = 'option';
      propObj['name'] = '选项';
      propObj['type'] = 'select';
      propObj['rw'] = 'rw';
      const props: Record<string, ESObject>[] = [];
      props.push(propObj);
      const tslObj: Record<string, ESObject> = {};
      tslObj['deviceType'] = 'alias_select';
      tslObj['name'] = '枚举别名';
      tslObj['properties'] = props as ESObject;
      const tsl: string = JSON.stringify(tslObj);
      const def: ThingModelDef = ThingModelParser.parse(tsl);
      expect(def.properties[0].type).assertEqual(PropertyType.ENUM);
    });

    it('should_accept_rw_readonly_alias', 0, () => {
      const props: Record<string, ESObject>[] = [];
      const rProp: Record<string, ESObject> = {};
      rProp['id'] = 'temp';
      rProp['name'] = '温度';
      rProp['type'] = 'float';
      rProp['rw'] = 'readonly';
      rProp['defaultValue'] = 25.5;
      props.push(rProp);
      const tslObj: Record<string, ESObject> = {};
      tslObj['deviceType'] = 'sensor';
      tslObj['name'] = '传感器';
      tslObj['properties'] = props as ESObject;
      const tsl: string = JSON.stringify(tslObj);
      const def: ThingModelDef = ThingModelParser.parse(tsl);
      expect(def.properties[0].rw).assertEqual('r');
    });

    it('should_accept_rw_read_alias', 0, () => {
      const props: Record<string, ESObject>[] = [];
      const rProp: Record<string, ESObject> = {};
      rProp['id'] = 'humidity';
      rProp['name'] = '湿度';
      rProp['type'] = 'float';
      rProp['rw'] = 'read';
      rProp['defaultValue'] = 50;
      props.push(rProp);
      const tslObj: Record<string, ESObject> = {};
      tslObj['deviceType'] = 'sensor2';
      tslObj['name'] = '传感器2';
      tslObj['properties'] = props as ESObject;
      const tsl: string = JSON.stringify(tslObj);
      const def: ThingModelDef = ThingModelParser.parse(tsl);
      expect(def.properties[0].rw).assertEqual('r');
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
      const def: ThingModelDef = ThingModelParser.parse(tsl);
      expect(def.properties[0].rw).assertEqual('rw');
    });

    it('should_reject_TSL_without_deviceType', 0, () => {
      const badObj: Record<string, ESObject> = {};
      badObj['name'] = 'NoType';
      badObj['properties'] = [] as ESObject;
      const tsl: string = JSON.stringify(badObj);
      let thrown: boolean = false;
      try {
        ThingModelParser.parse(tsl);
      } catch (_e) {
        thrown = true;
      }
      expect(thrown).assertTrue();
    });

    it('should_reject_TSL_without_name', 0, () => {
      const badObj: Record<string, ESObject> = {};
      badObj['deviceType'] = 'noname';
      badObj['properties'] = [] as ESObject;
      const tsl: string = JSON.stringify(badObj);
      let thrown: boolean = false;
      try {
        ThingModelParser.parse(tsl);
      } catch (_e) {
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
      let thrown: boolean = false;
      try {
        ThingModelParser.parse(tsl);
      } catch (_e) {
        thrown = true;
      }
      expect(thrown).assertTrue();
    });

    it('should_parse_enum_properties_with_options', 0, () => {
      const enumOpts: Record<string, string>[] = [];
      const opt1: Record<string, string> = {};
      opt1['value'] = 'cool';
      opt1['label'] = '制冷';
      const opt2: Record<string, string> = {};
      opt2['value'] = 'heat';
      opt2['label'] = '制热';
      enumOpts.push(opt1);
      enumOpts.push(opt2);
      const prop: Record<string, ESObject> = {};
      prop['id'] = 'mode';
      prop['name'] = '模式';
      prop['type'] = 'enum';
      prop['rw'] = 'rw';
      prop['defaultValue'] = 'cool';
      prop['enumValues'] = enumOpts as ESObject;
      const props: Record<string, ESObject>[] = [];
      props.push(prop);
      const tslObj: Record<string, ESObject> = {};
      tslObj['deviceType'] = 'enum_dev';
      tslObj['name'] = '枚举设备';
      tslObj['properties'] = props as ESObject;
      const tsl: string = JSON.stringify(tslObj);
      const def: ThingModelDef = ThingModelParser.parse(tsl);
      const modeProp: PropertyDef = def.properties[0];
      expect(modeProp.type).assertEqual(PropertyType.ENUM);
      expect(modeProp.enumValues !== undefined).assertTrue();
      expect(modeProp.enumValues!.length).assertEqual(2);
      expect(modeProp.enumValues![0].value).assertEqual('cool');
      expect(modeProp.enumValues![0].label).assertEqual('制冷');
    });

    it('should_parse_range_properties_with_constraints', 0, () => {
      const prop: Record<string, ESObject> = {};
      prop['id'] = 'temperature';
      prop['name'] = '温度';
      prop['type'] = 'range';
      prop['rw'] = 'rw';
      prop['defaultValue'] = 26;
      prop['min'] = 16;
      prop['max'] = 30;
      prop['step'] = 1;
      prop['unit'] = '°C';
      const props: Record<string, ESObject>[] = [];
      props.push(prop);
      const tslObj: Record<string, ESObject> = {};
      tslObj['deviceType'] = 'range_dev';
      tslObj['name'] = '范围设备';
      tslObj['properties'] = props as ESObject;
      const tsl: string = JSON.stringify(tslObj);
      const def: ThingModelDef = ThingModelParser.parse(tsl);
      const tempProp: PropertyDef = def.properties[0];
      expect(tempProp.type).assertEqual(PropertyType.RANGE);
      expect(tempProp.min).assertEqual(16);
      expect(tempProp.max).assertEqual(30);
      expect(tempProp.step).assertEqual(1);
      expect(tempProp.unit).assertEqual('°C');
    });

    it('should_parse_string_property_with_maxLength_and_pattern', 0, () => {
      const prop: Record<string, ESObject> = {};
      prop['id'] = 'label';
      prop['name'] = '标签';
      prop['type'] = 'string';
      prop['rw'] = 'rw';
      prop['defaultValue'] = '';
      prop['maxLength'] = 20;
      prop['pattern'] = '^[a-z]+$';
      const props: Record<string, ESObject>[] = [];
      props.push(prop);
      const tslObj: Record<string, ESObject> = {};
      tslObj['deviceType'] = 'text_dev';
      tslObj['name'] = '文本设备';
      tslObj['properties'] = props as ESObject;
      const tsl: string = JSON.stringify(tslObj);
      const def: ThingModelDef = ThingModelParser.parse(tsl);
      const labelProp: PropertyDef = def.properties[0];
      expect(labelProp.type).assertEqual(PropertyType.STRING);
      expect(labelProp.maxLength).assertEqual(20);
      expect(labelProp.pattern).assertEqual('^[a-z]+$');
    });

    it('should_parse_service_with_params', 0, () => {
      const svcParams: Record<string, ESObject>[] = [];
      const p1: Record<string, ESObject> = {};
      p1['id'] = 'powerState';
      p1['type'] = 'bool';
      p1['required'] = true;
      svcParams.push(p1);
      const svc: Record<string, ESObject> = {};
      svc['id'] = 'set_power';
      svc['name'] = '开关控制';
      svc['desc'] = '切换开关';
      svc['params'] = svcParams as ESObject;
      const svcs: Record<string, ESObject>[] = [];
      svcs.push(svc);
      const tslObj: Record<string, ESObject> = {};
      tslObj['deviceType'] = 'svc_dev';
      tslObj['name'] = '服务设备';
      tslObj['services'] = svcs as ESObject;
      const tsl: string = JSON.stringify(tslObj);
      const def: ThingModelDef = ThingModelParser.parse(tsl);
      expect(def.services.length).assertEqual(1);
      expect(def.services[0].id).assertEqual('set_power');
      expect(def.services[0].params.length).assertEqual(1);
      expect(def.services[0].params[0].id).assertEqual('powerState');
      expect(def.services[0].params[0].required).assertTrue();
    });

    it('should_parse_service_params_with_range_constraints', 0, () => {
      const p1: Record<string, ESObject> = {};
      p1['id'] = 'temperature';
      p1['type'] = 'range';
      p1['required'] = false;
      p1['min'] = 16;
      p1['max'] = 30;
      const svcParams: Record<string, ESObject>[] = [];
      svcParams.push(p1);
      const svc: Record<string, ESObject> = {};
      svc['id'] = 'set_ac';
      svc['name'] = '空调控制';
      svc['desc'] = '设置';
      svc['params'] = svcParams as ESObject;
      const svcs: Record<string, ESObject>[] = [];
      svcs.push(svc);
      const tslObj: Record<string, ESObject> = {};
      tslObj['deviceType'] = 'ac_dev';
      tslObj['name'] = '空调';
      tslObj['services'] = svcs as ESObject;
      const tsl: string = JSON.stringify(tslObj);
      const def: ThingModelDef = ThingModelParser.parse(tsl);
      const svcParam: ParamDef = def.services[0].params[0];
      expect(svcParam.id).assertEqual('temperature');
      expect(svcParam.min).assertEqual(16);
      expect(svcParam.max).assertEqual(30);
      expect(svcParam.required).assertFalse();
    });

    it('should_parse_events_with_fields', 0, () => {
      const fields: Record<string, string>[] = [];
      const f1: Record<string, string> = {};
      f1['id'] = 'powerState';
      f1['type'] = 'bool';
      f1['desc'] = '开关状态';
      fields.push(f1);
      const event: Record<string, ESObject> = {};
      event['id'] = 'DEVICE_STATE_CHANGED';
      event['name'] = '状态变更';
      event['fields'] = fields as ESObject;
      const events: Record<string, ESObject>[] = [];
      events.push(event);
      const tslObj: Record<string, ESObject> = {};
      tslObj['deviceType'] = 'event_dev';
      tslObj['name'] = '事件设备';
      tslObj['events'] = events as ESObject;
      const tsl: string = JSON.stringify(tslObj);
      const def: ThingModelDef = ThingModelParser.parse(tsl);
      expect(def.events.length).assertEqual(1);
      expect(def.events[0].id).assertEqual('DEVICE_STATE_CHANGED');
      expect(def.events[0].fields.length).assertEqual(1);
      expect(def.events[0].fields[0].id).assertEqual('powerState');
    });

    it('should_reject_invalid_JSON', 0, () => {
      let thrown: boolean = false;
      try {
        ThingModelParser.parse('not valid json {{{');
      } catch (_e) {
        thrown = true;
      }
      expect(thrown).assertTrue();
    });

    it('should_propagate_TSLParseError_deviceType', 0, () => {
      const badObj: Record<string, ESObject> = {};
      badObj['deviceType'] = 'mydevice';
      badObj['properties'] = [] as ESObject;
      const tsl: string = JSON.stringify(badObj);
      let thrown: boolean = false;
      try {
        ThingModelParser.parse(tsl);
      } catch (e) {
        thrown = true;
        // 验证错误信息中包含 deviceType
        const errMsg: string = (e as Error).message || '';
        expect(errMsg.includes('mydevice') || errMsg.includes('name')).assertTrue();
      }
      expect(thrown).assertTrue();
    });

  });
}
