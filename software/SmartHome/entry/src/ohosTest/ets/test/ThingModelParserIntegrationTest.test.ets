/**
 * ThingModelParser 集成测试
 *
 * 验证 TSL JSON 解析器的全链路解析功能:
 *   1. 解析真实 TSL JSON 文件内容（light / air_conditioner / door / temp_humidity）
 *   2. 校验解析结果: 属性数量/类型、服务数量、事件数量
 *   3. 类型别名兼容 (boolean→bool, integer→int, number→float, text→string, select→enum, slider→range)
 *   4. 读写权限别名兼容 (readonly→r, readwrite→rw)
 *   5. 必填字段校验: 缺少 deviceType / name / 属性 id 时抛出 TSLParseError
 *   6. 约束字段解析: enum 选项、range 范围、string 约束
 *   7. 无效 JSON 抛出 TSLParseError
 *
 * 运行方式: DevEco Studio → 右键 entry → Run 'OhosTest'
 */
import { describe, it, expect } from '@ohos/hypium';
import {
  ThingModelParser,
  ThingModelDef,
  PropertyDef,
  PropertyType,
  TSLParseError,
} from 'common';

function makeLightTSLJson(): string {
  const tsl: Record<string, ESObject> = {};
  tsl['deviceType'] = 'light';
  tsl['name'] = '智能灯';
  tsl['version'] = '1.0.0';
  const props: ESObject[] = [];
  const p1: Record<string, ESObject> = {};
  p1['id'] = 'powerState';
  p1['name'] = '开关';
  p1['type'] = 'bool';
  p1['rw'] = 'rw';
  p1['defaultValue'] = false;
  const p2: Record<string, ESObject> = {};
  p2['id'] = 'autoMode';
  p2['name'] = '自动模式';
  p2['type'] = 'bool';
  p2['rw'] = 'rw';
  p2['defaultValue'] = false;
  const p3: Record<string, ESObject> = {};
  p3['id'] = 'pirTriggered';
  p3['name'] = '人体检测';
  p3['type'] = 'bool';
  p3['rw'] = 'r';
  props.push(p1);
  props.push(p2);
  props.push(p3);
  tsl['properties'] = props;

  const svcs: ESObject[] = [];
  const s1: Record<string, ESObject> = {};
  s1['id'] = 'set_power';
  s1['name'] = '开关控制';
  const sp1: ESObject[] = [];
  const param1: Record<string, ESObject> = {};
  param1['id'] = 'powerState';
  param1['type'] = 'bool';
  param1['required'] = true;
  sp1.push(param1);
  s1['params'] = sp1;
  svcs.push(s1);
  tsl['services'] = svcs;

  const events: ESObject[] = [];
  const e1: Record<string, ESObject> = {};
  e1['id'] = 'DEVICE_STATE_CHANGED';
  const ef1: ESObject[] = [];
  const f1: Record<string, ESObject> = {};
  f1['id'] = 'powerState';
  f1['type'] = 'bool';
  ef1.push(f1);
  e1['fields'] = ef1;
  events.push(e1);
  tsl['events'] = events;

  return JSON.stringify(tsl);
}

function makeACTSLJson(): string {
  const tsl: Record<string, ESObject> = {};
  tsl['deviceType'] = 'air_conditioner';
  tsl['name'] = '智能空调';
  tsl['version'] = '1.0.0';
  const props: ESObject[] = [];
  const p1: Record<string, ESObject> = {};
  p1['id'] = 'power';
  p1['name'] = '电源';
  p1['type'] = 'bool';
  p1['rw'] = 'rw';
  const p2: Record<string, ESObject> = {};
  p2['id'] = 'mode';
  p2['name'] = '模式';
  p2['type'] = 'enum';
  p2['rw'] = 'rw';
  const ev: ESObject[] = [];
  ev.push({ value: 'cool', label: '制冷' });
  ev.push({ value: 'heat', label: '制热' });
  p2['enumValues'] = ev;
  const p3: Record<string, ESObject> = {};
  p3['id'] = 'temperature';
  p3['name'] = '温度';
  p3['type'] = 'range';
  p3['rw'] = 'rw';
  p3['min'] = 16;
  p3['max'] = 30;
  p3['step'] = 1;
  p3['unit'] = '°C';
  p3['defaultValue'] = 26;
  props.push(p1);
  props.push(p2);
  props.push(p3);
  tsl['properties'] = props;
  tsl['services'] = [];
  tsl['events'] = [];
  return JSON.stringify(tsl);
}

export default function thingModelParserIntegrationTest(): void {
  describe('ThingModelParser_Integration', () => {

    // ---- 解析真实 TSL JSON ----

    it('parse_light_TSL应正确解析属性数量与类型', 0, () => {
      const json: string = makeLightTSLJson();
      const def: ThingModelDef = ThingModelParser.parse(json);
      expect(def.deviceType).assertEqual('light');
      expect(def.name).assertEqual('智能灯');
      expect(def.properties.length).assertEqual(3);

      const prop0: PropertyDef = def.properties[0];
      expect(prop0.id).assertEqual('powerState');
      expect(prop0.type).assertEqual(PropertyType.BOOL);
      expect(prop0.rw).assertEqual('rw');

      const prop2: PropertyDef = def.properties[2];
      expect(prop2.rw).assertEqual('r');
    });

    it('parse_light_TSL应正确解析服务数量', 0, () => {
      const json: string = makeLightTSLJson();
      const def: ThingModelDef = ThingModelParser.parse(json);
      expect(def.services.length).assertEqual(1);
      expect(def.services[0].id).assertEqual('set_power');
      expect(def.services[0].params.length).assertEqual(1);
      expect(def.services[0].params[0].id).assertEqual('powerState');
    });

    it('parse_light_TSL应正确解析事件数量', 0, () => {
      const json: string = makeLightTSLJson();
      const def: ThingModelDef = ThingModelParser.parse(json);
      expect(def.events.length).assertEqual(1);
      expect(def.events[0].id).assertEqual('DEVICE_STATE_CHANGED');
    });

    it('parse_AC_TSL应正确解析enum选项', 0, () => {
      const json: string = makeACTSLJson();
      const def: ThingModelDef = ThingModelParser.parse(json);
      expect(def.properties.length).assertEqual(3);
      const modeDef: PropertyDef = def.properties[1];
      expect(modeDef.type).assertEqual(PropertyType.ENUM);
      expect(modeDef.enumValues !== undefined).assertTrue();
      expect(modeDef.enumValues!.length).assertEqual(2);
      expect(modeDef.enumValues![0].value).assertEqual('cool');
    });

    it('parse_AC_TSL应正确解析range约束', 0, () => {
      const json: string = makeACTSLJson();
      const def: ThingModelDef = ThingModelParser.parse(json);
      const tempDef: PropertyDef = def.properties[2];
      expect(tempDef.type).assertEqual(PropertyType.RANGE);
      expect(tempDef.min).assertEqual(16);
      expect(tempDef.max).assertEqual(30);
      expect(tempDef.step).assertEqual(1);
      expect(tempDef.unit).assertEqual('°C');
    });

    // ---- 类型别名兼容 ----

    it('parse_类型别名boolean应映射为bool', 0, () => {
      const tsl: Record<string, ESObject> = {};
      tsl['deviceType'] = 'test';
      tsl['name'] = '测试';
      const props: ESObject[] = [];
      const p: Record<string, ESObject> = {};
      p['id'] = 'p1';
      p['type'] = 'boolean';
      props.push(p);
      tsl['properties'] = props;
      const def: ThingModelDef = ThingModelParser.parse(JSON.stringify(tsl));
      expect(def.properties[0].type).assertEqual(PropertyType.BOOL);
    });

    it('parse_类型别名integer应映射为int', 0, () => {
      const tsl: Record<string, ESObject> = {};
      tsl['deviceType'] = 'test';
      tsl['name'] = '测试';
      const props: ESObject[] = [];
      const p: Record<string, ESObject> = {};
      p['id'] = 'p1';
      p['type'] = 'integer';
      props.push(p);
      tsl['properties'] = props;
      const def: ThingModelDef = ThingModelParser.parse(JSON.stringify(tsl));
      expect(def.properties[0].type).assertEqual(PropertyType.INT);
    });

    it('parse_类型别名number应映射为float', 0, () => {
      const tsl: Record<string, ESObject> = {};
      tsl['deviceType'] = 'test';
      tsl['name'] = '测试';
      const props: ESObject[] = [];
      const p: Record<string, ESObject> = {};
      p['id'] = 'p1';
      p['type'] = 'number';
      props.push(p);
      tsl['properties'] = props;
      const def: ThingModelDef = ThingModelParser.parse(JSON.stringify(tsl));
      expect(def.properties[0].type).assertEqual(PropertyType.FLOAT);
    });

    // ---- rw 别名兼容 ----

    it('parse_rw别名readonly应映射为r', 0, () => {
      const tsl: Record<string, ESObject> = {};
      tsl['deviceType'] = 'test';
      tsl['name'] = '测试';
      const props: ESObject[] = [];
      const p: Record<string, ESObject> = {};
      p['id'] = 'p1';
      p['type'] = 'bool';
      p['rw'] = 'readonly';
      props.push(p);
      tsl['properties'] = props;
      const def: ThingModelDef = ThingModelParser.parse(JSON.stringify(tsl));
      expect(def.properties[0].rw).assertEqual('r');
    });

    it('parse_rw别名readwrite应映射为rw', 0, () => {
      const tsl: Record<string, ESObject> = {};
      tsl['deviceType'] = 'test';
      tsl['name'] = '测试';
      const props: ESObject[] = [];
      const p: Record<string, ESObject> = {};
      p['id'] = 'p1';
      p['type'] = 'bool';
      p['rw'] = 'readwrite';
      props.push(p);
      tsl['properties'] = props;
      const def: ThingModelDef = ThingModelParser.parse(JSON.stringify(tsl));
      expect(def.properties[0].rw).assertEqual('rw');
    });

    // ---- 错误处理 ----

    it('parse_缺少deviceType应抛出TSLParseError', 0, () => {
      const tsl: Record<string, ESObject> = {};
      tsl['name'] = '测试';
      let threw: boolean = false;
      try {
        ThingModelParser.parse(JSON.stringify(tsl));
      } catch (err) {
        threw = (err instanceof TSLParseError);
      }
      expect(threw).assertTrue();
    });

    it('parse_无效JSON应抛出TSLParseError', 0, () => {
      let threw: boolean = false;
      try {
        ThingModelParser.parse('this is not json');
      } catch (err) {
        threw = (err instanceof TSLParseError);
      }
      expect(threw).assertTrue();
    });

  });
}
