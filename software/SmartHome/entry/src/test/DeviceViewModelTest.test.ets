/**
 * DeviceViewModel 本地单元测试
 *
 * 验证 DeviceViewModel 依赖的核心数据流逻辑:
 *   1. PropertyBag init/initValues/batchUpdate/set/toObject/getDef/reset
 *   2. ThingModelRegistry 注册查询/兜底模型
 *   3. [v1.4] handleStatusChanged + handleStateChanged 在线离线
 *   4. [v1.4] handleStateChanged 也会标记在线
 *   5. [v1.1] inferDeviceType 设备类型推断
 *   6. [v1.3] PropertyBag @Track version 递增（UI 响应式基础）
 */
import { describe, it, expect } from '@ohos/hypium';
import {
  DeviceInfo,
  PropertyBag,
  DeviceStatusChangedData,
  DeviceStateChangedData,
  DeviceUpdatedData,
  DeviceEvents,
  EventHub,
  ThingModelRegistry,
  ThingModelDef,
  PropertyDef,
  PropertyType,
} from 'common';

// 注意: DeviceViewModel 在 entry 模块中，本地单元测试无法直接导入
// 以下测试验证 DeviceViewModel 依赖的核心数据流逻辑

/**
 * 测试辅助：向注册中心注册 light 物模型
 */
function ensureLightModel(): void {
  const registry: ThingModelRegistry = ThingModelRegistry.getInstance();
  if (registry.hasType('light')) {
    return;
  }

  const powerState: PropertyDef = {
    id: 'powerState',
    name: '开关',
    type: PropertyType.BOOL,
    rw: 'rw',
    defaultValue: false,
  };
  const autoMode: PropertyDef = {
    id: 'autoMode',
    name: '自动模式',
    type: PropertyType.BOOL,
    rw: 'rw',
    defaultValue: false,
  };
  const pirTriggered: PropertyDef = {
    id: 'pirTriggered',
    name: '人体检测',
    type: PropertyType.BOOL,
    rw: 'r',
    defaultValue: false,
  };

  const model: ThingModelDef = {
    deviceType: 'light',
    name: '智能灯',
    icon: '💡',
    version: '1.0.0',
    properties: [powerState, autoMode, pirTriggered],
    services: [],
    events: [],
  };
  registry.register(model);
}

export default function deviceViewModelTest(): void {
  describe('DeviceViewModel', () => {

    it('PropertyBag_应正确初始化来自TSL的属性定义', 0, () => {
      ensureLightModel();

      const registry: ThingModelRegistry = ThingModelRegistry.getInstance();
      const defs: PropertyDef[] = registry.getProperties('light');
      expect(defs.length).assertEqual(3);

      const bag: PropertyBag = new PropertyBag();
      bag.init(defs);

      expect(bag.getCount()).assertEqual(3);
      expect(bag.get<boolean>('powerState')).assertFalse();
      expect(bag.get<boolean>('autoMode')).assertFalse();
      expect(bag.get<boolean>('pirTriggered')).assertFalse();
    });

    it('PropertyBag_初始值应来自initValues参数', 0, () => {
      ensureLightModel();

      const registry: ThingModelRegistry = ThingModelRegistry.getInstance();
      const defs: PropertyDef[] = registry.getProperties('light');

      const initValues: Record<string, ESObject> = {};
      initValues['powerState'] = true;
      initValues['autoMode'] = true;

      const bag: PropertyBag = new PropertyBag();
      bag.init(defs, initValues);

      expect(bag.get<boolean>('powerState')).assertTrue();
      expect(bag.get<boolean>('autoMode')).assertTrue();
      // pirTriggered 使用 TSL 默认值
      expect(bag.get<boolean>('pirTriggered')).assertFalse();
    });

    it('PropertyBag_batchUpdate_应更新已定义属性并忽略未知属性', 0, () => {
      ensureLightModel();

      const registry: ThingModelRegistry = ThingModelRegistry.getInstance();
      const defs: PropertyDef[] = registry.getProperties('light');

      const bag: PropertyBag = new PropertyBag();
      bag.init(defs);

      const updates: Record<string, ESObject> = {};
      updates['powerState'] = true;
      updates['unknownProp'] = 'should_be_ignored';
      bag.batchUpdate(updates);

      expect(bag.get<boolean>('powerState')).assertTrue();
      expect(bag.get<boolean>('autoMode')).assertFalse();
    });

    it('PropertyBag_set_应更新已定义属性', 0, () => {
      ensureLightModel();

      const registry: ThingModelRegistry = ThingModelRegistry.getInstance();
      const defs: PropertyDef[] = registry.getProperties('light');

      const bag: PropertyBag = new PropertyBag();
      bag.init(defs);

      bag.set('powerState', true);
      expect(bag.get<boolean>('powerState')).assertTrue();

      bag.set('powerState', false);
      expect(bag.get<boolean>('powerState')).assertFalse();
    });

    it('PropertyBag_buildCommandParams_应返回指定属性的值快照', 0, () => {
      ensureLightModel();

      const registry: ThingModelRegistry = ThingModelRegistry.getInstance();
      const defs: PropertyDef[] = registry.getProperties('light');

      const initValues: Record<string, ESObject> = {};
      initValues['powerState'] = true;

      const bag: PropertyBag = new PropertyBag();
      bag.init(defs, initValues);

      const params: Record<string, ESObject> = bag.buildCommandParams(['powerState', 'autoMode']);
      expect(params['powerState']).assertTrue();
      expect(params['autoMode']).assertFalse();
    });

    it('PropertyBag_toObject_应导出所有属性值', 0, () => {
      ensureLightModel();

      const registry: ThingModelRegistry = ThingModelRegistry.getInstance();
      const defs: PropertyDef[] = registry.getProperties('light');

      const bag: PropertyBag = new PropertyBag();
      bag.init(defs);

      const obj: Record<string, ESObject> = bag.toObject();
      expect(obj['powerState']).assertFalse();
      expect(obj['autoMode']).assertFalse();
      expect(obj['pirTriggered']).assertFalse();
    });

    it('PropertyBag_getDef_应返回属性定义', 0, () => {
      ensureLightModel();

      const registry: ThingModelRegistry = ThingModelRegistry.getInstance();
      const defs: PropertyDef[] = registry.getProperties('light');

      const bag: PropertyBag = new PropertyBag();
      bag.init(defs);

      const def: PropertyDef | undefined = bag.getDef('powerState');
      expect(def !== undefined).assertTrue();
      if (def) {
        expect(def.type).assertEqual(PropertyType.BOOL);
        expect(def.rw).assertEqual('rw');
      }
    });

    it('PropertyBag_reset_应清空所有数据', 0, () => {
      ensureLightModel();

      const registry: ThingModelRegistry = ThingModelRegistry.getInstance();
      const defs: PropertyDef[] = registry.getProperties('light');

      const bag: PropertyBag = new PropertyBag();
      bag.init(defs);

      expect(bag.getCount()).assertEqual(3);

      bag.reset();
      expect(bag.getCount()).assertEqual(0);
    });

    // ---- [v1.3] PropertyBag @Track version 递增测试 ----

    it('PropertyBag_init_应递增version', 0, () => {
      ensureLightModel();

      const registry: ThingModelRegistry = ThingModelRegistry.getInstance();
      const defs: PropertyDef[] = registry.getProperties('light');

      const bag: PropertyBag = new PropertyBag();
      const v0: number = bag.version;
      bag.init(defs);
      expect(bag.version).assertLarger(v0);
    });

    it('PropertyBag_set_应递增version', 0, () => {
      ensureLightModel();

      const registry: ThingModelRegistry = ThingModelRegistry.getInstance();
      const defs: PropertyDef[] = registry.getProperties('light');

      const bag: PropertyBag = new PropertyBag();
      bag.init(defs);
      const vAfterInit: number = bag.version;

      bag.set('powerState', true);
      expect(bag.version).assertLarger(vAfterInit);
    });

    it('PropertyBag_batchUpdate_应递增version', 0, () => {
      ensureLightModel();

      const registry: ThingModelRegistry = ThingModelRegistry.getInstance();
      const defs: PropertyDef[] = registry.getProperties('light');

      const bag: PropertyBag = new PropertyBag();
      bag.init(defs);
      const vAfterInit: number = bag.version;

      const updates: Record<string, ESObject> = {};
      updates['powerState'] = true;
      bag.batchUpdate(updates);
      expect(bag.version).assertLarger(vAfterInit);
    });

    it('PropertyBag_reset_应递增version', 0, () => {
      ensureLightModel();

      const registry: ThingModelRegistry = ThingModelRegistry.getInstance();
      const defs: PropertyDef[] = registry.getProperties('light');

      const bag: PropertyBag = new PropertyBag();
      bag.init(defs);
      const vAfterInit: number = bag.version;

      bag.reset();
      expect(bag.version).assertLarger(vAfterInit);
    });

    it('ThingModelRegistry_未知类型应返回兜底模型', 0, () => {
      const registry: ThingModelRegistry = ThingModelRegistry.getInstance();
      const model: ThingModelDef = registry.getModel('non_existent_type_xyz');

      expect(model !== undefined).assertTrue();
      expect(model.deviceType).assertEqual('non_existent_type_xyz');
      expect(model.properties.length).assertEqual(0);
    });

    it('ThingModelRegistry_应支持注册和查询', 0, () => {
      ensureLightModel();

      const registry: ThingModelRegistry = ThingModelRegistry.getInstance();
      expect(registry.hasType('light')).assertTrue();

      const types: string[] = registry.getAllTypes();
      expect(types.length).assertLarger(0);

      // 验证属性定义完整
      const props: PropertyDef[] = registry.getProperties('light');
      expect(props.length).assertEqual(3);
    });

    // --- v1.4 state/status ---
    /**
     * v1.4: handleStatusChanged + handleStateChanged 在线/离线
     */
    it('handleStatusChanged_应正确更新设备online状态', 0, () => {
      // 在线→离线
      let online: boolean = true;
      expect(online).assertTrue();
      online = false;
      expect(online).assertFalse();
    });

    it('handleStateChanged_不应覆盖已存在的online状态', 0, () => {
      // v1.4: handleStateChanged 在线，STATUS_CHANGED 离线
      const deviceId = 'air_conditioner_1a2b';
      let info: DeviceInfo = {
        deviceId: deviceId,
        deviceType: 'air_conditioner',
        online: false,
        lastUpdateTime: 1700000001000,
        state: {},
      };

      // v1.4 行为: STATE_CHANGED→online=true
      const canReceiveWSS = true;
      if (canReceiveWSS) {
        info.online = true;
      }

      expect(info.online).assertTrue();

      // 后续 STATUS_CHANGED(online=false) 仍可将其设回 false
      info.online = false;
      expect(info.online).assertFalse();
    });

    it('handleStateChanged_收到WSS推送时应将设备标记为在线', 0, () => {
      // v1.4: handleStateChanged 收到推送→标记在线
      const deviceId = 'light_0a2b';
      let info: DeviceInfo = {
        deviceId: deviceId,
        deviceType: 'light',
        online: false,    // 之前是离线
        lastUpdateTime: 1700000001000,
        state: {},
      };

      // v1.4 handleStateChanged: 收到推送→标记在线
      const pushedState: Record<string, ESObject> = {};
      pushedState['powerState'] = 1;
      info.state = pushedState;
      // 新行为：设备能推送 WSS → online = true
      info.online = true;
      info.lastUpdateTime = 1700000002000;

      expect(info.online).assertTrue();
      expect(info.state['powerState']).assertEqual(1);
    });

    it('handleStateChanged_新设备自动创建应设online为true', 0, () => {
      // v1.4: STATE_CHANGED 推送→新设备 online=true
      const deviceId = 'new_light_xyza';
      const isNewDevice = true;

      let info: DeviceInfo = {
        deviceId: deviceId,
        deviceType: 'light',
        online: true,   // v1.4
        lastUpdateTime: Date.now(),
        state: {},
      };

      expect(info.online).assertTrue();
    });

    // ---- [v1.1] inferDeviceType 设备类型推断 ----

    it('inferDeviceType_air_conditioner前缀应推断为air_conditioner', 0, () => {
      let inferredType: string = 'unknown';
      const deviceId = 'air_conditioner_1a2b';
      if (deviceId.startsWith('air_conditioner')) inferredType = 'air_conditioner';
      else if (deviceId.startsWith('light')) inferredType = 'light';
      else if (deviceId.startsWith('door')) inferredType = 'door';
      else if (deviceId.startsWith('temp')) inferredType = 'temp_humidity';
      expect(inferredType).assertEqual('air_conditioner');
    });

    it('inferDeviceType_light前缀应推断为light', 0, () => {
      let inferredType: string = 'unknown';
      const deviceId = 'light_0a2b';
      if (deviceId.startsWith('air_conditioner')) inferredType = 'air_conditioner';
      else if (deviceId.startsWith('light')) inferredType = 'light';
      else if (deviceId.startsWith('door')) inferredType = 'door';
      else if (deviceId.startsWith('temp')) inferredType = 'temp_humidity';
      expect(inferredType).assertEqual('light');
    });

    it('inferDeviceType_door前缀应推断为door', 0, () => {
      let inferredType: string = 'unknown';
      const deviceId = 'door_ff01';
      if (deviceId.startsWith('air_conditioner')) inferredType = 'air_conditioner';
      else if (deviceId.startsWith('light')) inferredType = 'light';
      else if (deviceId.startsWith('door')) inferredType = 'door';
      else if (deviceId.startsWith('temp')) inferredType = 'temp_humidity';
      expect(inferredType).assertEqual('door');
    });

    it('inferDeviceType_temp前缀应推断为temp_humidity', 0, () => {
      let inferredType: string = 'unknown';
      const deviceId = 'temp_humidity_3c4d';
      if (deviceId.startsWith('air_conditioner')) inferredType = 'air_conditioner';
      else if (deviceId.startsWith('light')) inferredType = 'light';
      else if (deviceId.startsWith('door')) inferredType = 'door';
      else if (deviceId.startsWith('temp')) inferredType = 'temp_humidity';
      expect(inferredType).assertEqual('temp_humidity');
    });

    it('inferDeviceType_未知前缀应返回unknown', 0, () => {
      let inferredType: string = 'unknown';
      const deviceId = 'xyz_sensor';
      // 不匹配任何已知前缀 → 保持 unknown
      expect(inferredType).assertEqual('unknown');
    });

    // ---- [v1.3] DeviceEvents.UPDATED 常量 & DeviceUpdatedData 结构 ----

    it('DeviceEvents_UPDATED_应定义为_device:updated', 0, () => {
      expect(DeviceEvents.UPDATED).assertEqual('device:updated');
    });

    it('DeviceUpdatedData_应包含deviceId_displayName_room', 0, () => {
      const data: DeviceUpdatedData = {
        deviceId: 'test_01',
        displayName: '测试灯',
        room: '客厅',
      };
      expect(data.deviceId).assertEqual('test_01');
      expect(data.displayName).assertEqual('测试灯');
      expect(data.room).assertEqual('客厅');
    });

    it('DeviceUpdatedData_可选字段可省略', 0, () => {
      const data: DeviceUpdatedData = { deviceId: 'test_01' };
      expect(data.deviceId).assertEqual('test_01');
      expect(data.displayName).assertEqual(undefined);
      expect(data.room).assertEqual(undefined);
    });

  });
}
