/**
 * ServiceInvoker 集成测试
 *
 * 验证服务调用器在 ohosTest 环境中的核心行为:
 *   1. 实例化 ServiceInvoker 绑定 deviceId
 *   2. validateParams() 在设备测试环境中的行为一致性
 *   3. ServiceInvoker + DeviceDetailHelper.findServiceForProperty 链路验证
 *   4. 完整参数校验覆盖（必填、范围、枚举、类型）
 *
 * 运行方式: DevEco Studio → 右键 entry → Run 'OhosTest'
 */
import { describe, it, expect } from '@ohos/hypium';
import {
  ServiceInvoker,
  ValidationResult,
  DeviceDetailHelper,
  ParamDef,
  PropertyType,
  ServiceDef,
  EnumOption,
} from 'common';

// ============================================================
// 构造辅助函数
// ============================================================

function makeParam(id: string, type: PropertyType, required: boolean): ParamDef {
  const def: ParamDef = {
    id: id,
    type: type,
    required: required,
  } as ParamDef;
  return def;
}

function makeRangeParam(id: string, required: boolean, min: number, max: number): ParamDef {
  const def: ParamDef = {
    id: id,
    type: PropertyType.RANGE,
    required: required,
    min: min,
    max: max,
  } as ParamDef;
  return def;
}

function makeEnumParam(id: string, required: boolean, enumValues: EnumOption[]): ParamDef {
  const def: ParamDef = {
    id: id,
    type: PropertyType.ENUM,
    required: required,
    enumValues: enumValues,
  } as ParamDef;
  return def;
}

function makeEnumOption(value: string, label: string): EnumOption {
  const opt: EnumOption = { value: value, label: label };
  return opt;
}

function makeServiceDef(id: string, paramDefs: ParamDef[]): ServiceDef {
  const svc: ServiceDef = {
    id: id,
    name: id,
    desc: '',
    params: paramDefs,
  } as ServiceDef;
  return svc;
}

export default function ServiceInvokerIntegrationTest(): void {
  describe('ServiceInvoker.Integration', () => {

    // ---- 8.1 实例化与 deviceId 绑定 ----

    it('should_create_instance_with_device_id', 0, () => {
      const invoker: ServiceInvoker = new ServiceInvoker('light_01');
      expect(typeof invoker).assertEqual('object');
      expect(invoker !== null).assertTrue();
    });

    it('should_create_instance_for_different_devices', 0, () => {
      const invoker1: ServiceInvoker = new ServiceInvoker('light_01');
      const invoker2: ServiceInvoker = new ServiceInvoker('air_conditioner_1a2b');
      expect(invoker1 !== null).assertTrue();
      expect(invoker2 !== null).assertTrue();
      expect(invoker1 !== invoker2).assertTrue();
    });

    // ---- 8.2 参数校验在设备环境中的一致性 ----

    it('should_validate_params_integration_all_pass', 0, () => {
      const defs: ParamDef[] = [
        makeParam('powerState', PropertyType.BOOL, true),
        makeParam('autoMode', PropertyType.BOOL, false),
      ];
      const params: Record<string, ESObject> = {
        'powerState': true,
        'autoMode': false,
      };
      const result: ValidationResult = ServiceInvoker.validateParams(params, defs);
      expect(result.valid).assertTrue();
      expect(result.errors.length).assertEqual(0);
    });

    it('should_validate_params_integration_fail_on_required', 0, () => {
      const defs: ParamDef[] = [
        makeParam('powerState', PropertyType.BOOL, true),
      ];
      const params: Record<string, ESObject> = {};
      const result: ValidationResult = ServiceInvoker.validateParams(params, defs);
      expect(result.valid).assertFalse();
      expect(result.errors.length).assertEqual(1);
      expect(result.errors[0].paramId).assertEqual('powerState');
      expect(result.errors[0].message.indexOf('缺少必填参数') >= 0).assertTrue();
    });

    it('should_validate_AC_service_params', 0, () => {
      const modeOptions: EnumOption[] = [
        makeEnumOption('cool', '制冷'),
        makeEnumOption('heat', '制热'),
        makeEnumOption('fan', '送风'),
        makeEnumOption('dehumidify', '除湿'),
        makeEnumOption('auto', '自动'),
      ];

      const defs: ParamDef[] = [
        makeParam('power', PropertyType.BOOL, false),
        makeEnumParam('mode', false, modeOptions),
        makeRangeParam('temperature', false, 16, 30),
        makeEnumParam('fanSpeed', false, [
          makeEnumOption('auto', '自动'),
          makeEnumOption('low', '低'),
          makeEnumOption('mid', '中'),
          makeEnumOption('high', '高'),
        ]),
      ];

      // 完整合法参数
      const good: Record<string, ESObject> = {
        'power': true,
        'mode': 'cool',
        'temperature': 26,
        'fanSpeed': 'auto',
      };
      const r1: ValidationResult = ServiceInvoker.validateParams(good, defs);
      expect(r1.valid).assertTrue();

      // 无效枚举 + 超出范围
      const bad: Record<string, ESObject> = {
        'mode': 'turbo',
        'temperature': 50,
      };
      const r2: ValidationResult = ServiceInvoker.validateParams(bad, defs);
      expect(r2.valid).assertFalse();
      expect(r2.errors.length >= 2).assertTrue();
    });

    // ---- 8.3 ServiceInvoker + DeviceDetailHelper 链路 ----

    it('should_chain_DeviceDetailHelper_find_service_then_validate', 0, () => {
      const modeOptions: EnumOption[] = [
        makeEnumOption('cool', '制冷'),
        makeEnumOption('heat', '制热'),
      ];

      // 模拟 TSL 服务定义 (如 air_conditioner.set_ac)
      const acService: ServiceDef = makeServiceDef('set_ac', [
        makeParam('power', PropertyType.BOOL, false),
        makeEnumParam('mode', false, modeOptions),
        makeRangeParam('temperature', false, 16, 30),
      ]);

      const services: ServiceDef[] = [acService];

      // Step 1: 通过 DeviceDetailHelper 查找属性对应的服务
      const found: ServiceDef | undefined = DeviceDetailHelper.findServiceForProperty('mode', services);
      expect(found !== undefined).assertTrue();
      if (found) {
        expect(found.id).assertEqual('set_ac');

        // Step 2: 用 ServiceInvoker 校验该服务的参数
        const params: Record<string, ESObject> = {
          'mode': 'cool',
          'temperature': 26,
        };
        const result: ValidationResult = ServiceInvoker.validateParams(params, found.params);
        expect(result.valid).assertTrue();
      }
    });

    it('should_chain_fail_with_invalid_enum_on_found_service', 0, () => {
      const modeOptions: EnumOption[] = [
        makeEnumOption('cool', '制冷'),
        makeEnumOption('heat', '制热'),
      ];
      const acService: ServiceDef = makeServiceDef('set_ac', [
        makeEnumParam('mode', true, modeOptions),
      ]);
      const services: ServiceDef[] = [acService];

      const found: ServiceDef | undefined = DeviceDetailHelper.findServiceForProperty('mode', services);
      expect(found !== undefined).assertTrue();
      if (found) {
        const params: Record<string, ESObject> = { 'mode': 'invalid_mode' };
        const result: ValidationResult = ServiceInvoker.validateParams(params, found.params);
        expect(result.valid).assertFalse();
      }
    });

    // ---- 8.4 边界与特殊场景 ----

    it('should_collect_all_validation_errors', 0, () => {
      const defs: ParamDef[] = [
        makeParam('power', PropertyType.BOOL, true),
        makeEnumParam('mode', true, [
          makeEnumOption('cool', '制冷'),
          makeEnumOption('heat', '制热'),
        ]),
        makeRangeParam('temperature', false, 16, 30),
      ];

      const params: Record<string, ESObject> = {}; // 全部缺失
      const result: ValidationResult = ServiceInvoker.validateParams(params, defs);
      expect(result.valid).assertFalse();
      // power 缺失 + mode 缺失
      expect(result.errors.length).assertEqual(2);
    });

    it('should_pass_with_no_param_defs', 0, () => {
      const empty: ParamDef[] = [];
      const params: Record<string, ESObject> = { 'anything': 'goes' };
      const result: ValidationResult = ServiceInvoker.validateParams(params, empty);
      expect(result.valid).assertTrue();
    });
  });
}
