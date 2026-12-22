/**
 * DeviceDetailHelper 集成测试
 *
 * 验证设备详情辅助类的全链路逻辑:
 *   1. groupProperties → 将属性按 type+rw 分类为 4 个 UI 面板组
 *   2. findServiceForProperty → 根据 propertyId 查找关联 ServiceDef
 *   3. buildServiceParams → 从 PropertyBag 值构建服务调用参数（含 override 覆盖）
 *   4. GroupLabels 常量校验
 *
 * 使用真实 TSL 数据（从 light/AC TSL 文件手工构造 PropertyDef）进行验证。
 *
 * 运行方式: DevEco Studio → 右键 entry → Run 'OhosTest'
 */
import { describe, it, expect } from '@ohos/hypium';
import {
  DeviceDetailHelper,
  PropertyGroups,
  ServiceDef,
  ParamDef,
  PropertyDef,
  PropertyType,
  EnumOption,
  GroupLabels,
  PropertyOverride,
} from 'common';

function makeLightProperties(): PropertyDef[] {
  const defs: PropertyDef[] = [];
  const powerState: PropertyDef = {
    id: 'powerState', name: '开关', type: PropertyType.BOOL, rw: 'rw', defaultValue: false,
  };
  const autoMode: PropertyDef = {
    id: 'autoMode', name: '自动模式', type: PropertyType.BOOL, rw: 'rw', defaultValue: false,
  };
  const pirTriggered: PropertyDef = {
    id: 'pirTriggered', name: '人体检测', type: PropertyType.BOOL, rw: 'r', defaultValue: false,
  };
  defs.push(powerState);
  defs.push(autoMode);
  defs.push(pirTriggered);
  return defs;
}

function makeACProperties(): PropertyDef[] {
  const defs: PropertyDef[] = [];
  const power: PropertyDef = {
    id: 'power', name: '电源', type: PropertyType.BOOL, rw: 'rw', defaultValue: false,
  };
  const modeOpts: EnumOption[] = [];
  modeOpts.push({ value: 'cool', label: '制冷' });
  modeOpts.push({ value: 'heat', label: '制热' });
  modeOpts.push({ value: 'auto', label: '自动' });
  const mode: PropertyDef = {
    id: 'mode', name: '模式', type: PropertyType.ENUM, rw: 'rw', defaultValue: 'cool', enumValues: modeOpts,
  };
  const temperature: PropertyDef = {
    id: 'temperature', name: '温度', type: PropertyType.RANGE, rw: 'rw', defaultValue: 26, min: 16, max: 30, step: 1, unit: '°C',
  };
  const humidity: PropertyDef = {
    id: 'humidity', name: '湿度', type: PropertyType.FLOAT, rw: 'r', defaultValue: 60.0,
  };
  defs.push(power);
  defs.push(mode);
  defs.push(temperature);
  defs.push(humidity);
  return defs;
}

function makeLightServices(): ServiceDef[] {
  const svcs: ServiceDef[] = [];
  const p1: ParamDef = { id: 'powerState', type: PropertyType.BOOL, required: true };
  const setPower: ServiceDef = {
    id: 'set_power', name: '开关控制', desc: '切换灯的开关状态', params: [p1],
  };
  const p2: ParamDef = { id: 'autoMode', type: PropertyType.BOOL, required: true };
  const setAuto: ServiceDef = {
    id: 'set_auto_mode', name: '自动模式切换', desc: '启用/关闭自动模式', params: [p2],
  };
  svcs.push(setPower);
  svcs.push(setAuto);
  return svcs;
}

export default function deviceDetailHelperIntegrationTest(): void {
  describe('DeviceDetailHelper_Integration', () => {

    // ---- groupProperties ----

    it('groupProperties_应把rw布尔归入boolGroup', 0, () => {
      const groups: PropertyGroups = DeviceDetailHelper.groupProperties(makeLightProperties());
      expect(groups.boolGroup.length).assertEqual(2);
      expect(groups.boolGroup[0].id).assertEqual('powerState');
      expect(groups.boolGroup[1].id).assertEqual('autoMode');
    });

    it('groupProperties_应把r属性归入readonlyGroup', 0, () => {
      const groups: PropertyGroups = DeviceDetailHelper.groupProperties(makeLightProperties());
      expect(groups.readonlyGroup.length).assertEqual(1);
      expect(groups.readonlyGroup[0].id).assertEqual('pirTriggered');
    });

    it('groupProperties_应把enum归入enumGroup', 0, () => {
      const groups: PropertyGroups = DeviceDetailHelper.groupProperties(makeACProperties());
      expect(groups.enumGroup.length).assertEqual(1);
      expect(groups.enumGroup[0].id).assertEqual('mode');
    });

    it('groupProperties_应把range归入rangeGroup', 0, () => {
      const groups: PropertyGroups = DeviceDetailHelper.groupProperties(makeACProperties());
      expect(groups.rangeGroup.length).assertEqual(1);
      expect(groups.rangeGroup[0].id).assertEqual('temperature');
    });

    it('groupProperties_只读float也应归入readonlyGroup', 0, () => {
      const groups: PropertyGroups = DeviceDetailHelper.groupProperties(makeACProperties());
      expect(groups.readonlyGroup.length).assertEqual(1);
      expect(groups.readonlyGroup[0].id).assertEqual('humidity');
      expect(groups.readonlyGroup[0].type).assertEqual(PropertyType.FLOAT);
    });

    it('groupProperties_空列表应返回所有组为空', 0, () => {
      const groups: PropertyGroups = DeviceDetailHelper.groupProperties([]);
      expect(groups.boolGroup.length).assertEqual(0);
      expect(groups.enumGroup.length).assertEqual(0);
      expect(groups.rangeGroup.length).assertEqual(0);
      expect(groups.readonlyGroup.length).assertEqual(0);
    });

    it('groupProperties_混合属性应正确分到各自组', 0, () => {
      const groups: PropertyGroups = DeviceDetailHelper.groupProperties(makeACProperties());
      // AC: 1 bool(rw) + 1 enum(rw) + 1 range(rw) + 1 float(r)
      expect(groups.boolGroup.length).assertEqual(1);
      expect(groups.enumGroup.length).assertEqual(1);
      expect(groups.rangeGroup.length).assertEqual(1);
      expect(groups.readonlyGroup.length).assertEqual(1);
    });

    // ---- findServiceForProperty ----

    it('findServiceForProperty_应找到关联服务', 0, () => {
      const svc: ServiceDef | undefined = DeviceDetailHelper.findServiceForProperty('powerState', makeLightServices());
      expect(svc !== undefined).assertTrue();
      expect(svc!.id).assertEqual('set_power');
    });

    it('findServiceForProperty_不应匹配到无关服务', 0, () => {
      const svc: ServiceDef | undefined = DeviceDetailHelper.findServiceForProperty('autoMode', makeLightServices());
      expect(svc !== undefined).assertTrue();
      expect(svc!.id).assertEqual('set_auto_mode');
    });

    it('findServiceForProperty_无匹配应返回undefined', 0, () => {
      const svc: ServiceDef | undefined = DeviceDetailHelper.findServiceForProperty('noSuchProp', makeLightServices());
      expect(svc === undefined).assertTrue();
    });

    it('findServiceForProperty_空服务列表应返回undefined', 0, () => {
      const svc: ServiceDef | undefined = DeviceDetailHelper.findServiceForProperty('powerState', []);
      expect(svc === undefined).assertTrue();
    });

    // ---- buildServiceParams ----

    it('buildServiceParams_应从values构建参数', 0, () => {
      const svc: ServiceDef = makeLightServices()[0];
      const values: Map<string, ESObject> = new Map<string, ESObject>();
      values.set('powerState', true);
      const params: Record<string, ESObject> = DeviceDetailHelper.buildServiceParams(svc, values);
      expect(params['powerState']).assertEqual(true);
    });

    it('buildServiceParams_override应覆盖values中的值', 0, () => {
      const svc: ServiceDef = makeLightServices()[0];
      const values: Map<string, ESObject> = new Map<string, ESObject>();
      values.set('powerState', false);
      const override: PropertyOverride = { propId: 'powerState', value: true };
      const params: Record<string, ESObject> = DeviceDetailHelper.buildServiceParams(svc, values, override);
      expect(params['powerState']).assertEqual(true);
    });

    it('buildServiceParams_缺少values时应从override取值', 0, () => {
      const svc: ServiceDef = makeLightServices()[0];
      const values: Map<string, ESObject> = new Map<string, ESObject>();
      const override: PropertyOverride = { propId: 'powerState', value: true };
      const params: Record<string, ESObject> = DeviceDetailHelper.buildServiceParams(svc, values, override);
      expect(params['powerState']).assertEqual(true);
    });

    // ---- GroupLabels ----

    it('GroupLabels_应有4个分组标签', 0, () => {
      expect(typeof GroupLabels.BOOL).assertEqual('string');
      expect(typeof GroupLabels.ENUM).assertEqual('string');
      expect(typeof GroupLabels.RANGE).assertEqual('string');
      expect(typeof GroupLabels.READONLY).assertEqual('string');
    });

  });
}
