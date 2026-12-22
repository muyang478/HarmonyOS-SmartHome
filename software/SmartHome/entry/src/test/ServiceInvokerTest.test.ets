/**
 * ServiceInvoker 本地单元测试
 *
 * 验证服务调用的纯逻辑核心:
 *   1. validateParams() → 必填检查、范围检查、枚举检查、混合校验、空参数
 *   2. ValidationResult 结构正确性
 *
 * 注: invoke() 方法依赖 NetworkService.post() (平台 API)，
 *    集成测试位于 entry/src/ohosTest/ets/test/ServiceInvokerTest.test.ets
 */
import { describe, it, expect } from '@ohos/hypium';
import {
  ServiceInvoker,
  ValidationResult,
  ValidationError,
  ParamDef,
  PropertyType,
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

function makeIntParam(id: string, required: boolean, min: number, max: number): ParamDef {
  const def: ParamDef = {
    id: id,
    type: PropertyType.INT,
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

function makeEnum(entries: Array<[string, string]>): EnumOption[] {
  const values: EnumOption[] = [];
  for (const entry of entries) {
    const opt: EnumOption = { value: entry[0], label: entry[1] };
    values.push(opt);
  }
  return values;
}

export default function ServiceInvokerTest(): void {
  describe('ServiceInvoker.validateParams', () => {

    // ---- 必填检查 ----

    it('should_pass_when_required_param_provided', 0, () => {
      const defs: ParamDef[] = [
        makeParam('powerState', PropertyType.BOOL, true),
      ];
      const params: Record<string, ESObject> = { 'powerState': true };
      const result: ValidationResult = ServiceInvoker.validateParams(params, defs);
      expect(result.valid).assertTrue();
      expect(result.errors.length).assertEqual(0);
    });

    it('should_fail_when_required_param_missing', 0, () => {
      const defs: ParamDef[] = [
        makeParam('powerState', PropertyType.BOOL, true),
      ];
      const params: Record<string, ESObject> = {};
      const result: ValidationResult = ServiceInvoker.validateParams(params, defs);
      expect(result.valid).assertFalse();
      expect(result.errors.length).assertEqual(1);
      expect(result.errors[0].paramId).assertEqual('powerState');
    });

    it('should_fail_when_required_param_is_null', 0, () => {
      const defs: ParamDef[] = [
        makeParam('powerState', PropertyType.BOOL, true),
      ];
      const params: Record<string, ESObject> = { 'powerState': null };
      const result: ValidationResult = ServiceInvoker.validateParams(params, defs);
      expect(result.valid).assertFalse();
    });

    it('should_pass_when_optional_param_omitted', 0, () => {
      const defs: ParamDef[] = [
        makeParam('powerState', PropertyType.BOOL, true),
        makeParam('optionalField', PropertyType.STRING, false),
      ];
      const params: Record<string, ESObject> = { 'powerState': true };
      const result: ValidationResult = ServiceInvoker.validateParams(params, defs);
      expect(result.valid).assertTrue();
    });

    it('should_collect_multiple_required_errors', 0, () => {
      const defs: ParamDef[] = [
        makeParam('power', PropertyType.BOOL, true),
        makeParam('mode', PropertyType.ENUM, true),
      ];
      const params: Record<string, ESObject> = {};
      const result: ValidationResult = ServiceInvoker.validateParams(params, defs);
      expect(result.valid).assertFalse();
      expect(result.errors.length).assertEqual(2);
    });

    // ---- 范围检查 ----

    it('should_pass_when_range_value_within_bounds', 0, () => {
      const defs: ParamDef[] = [
        makeRangeParam('temperature', true, 16, 30),
      ];
      const params: Record<string, ESObject> = { 'temperature': 26 };
      const result: ValidationResult = ServiceInvoker.validateParams(params, defs);
      expect(result.valid).assertTrue();
    });

    it('should_fail_when_range_value_below_min', 0, () => {
      const defs: ParamDef[] = [
        makeRangeParam('temperature', true, 16, 30),
      ];
      const params: Record<string, ESObject> = { 'temperature': 10 };
      const result: ValidationResult = ServiceInvoker.validateParams(params, defs);
      expect(result.valid).assertFalse();
      expect(result.errors[0].paramId).assertEqual('temperature');
      expect(result.errors[0].message.indexOf('低于最小值') >= 0).assertTrue();
    });

    it('should_fail_when_range_value_above_max', 0, () => {
      const defs: ParamDef[] = [
        makeRangeParam('temperature', true, 16, 30),
      ];
      const params: Record<string, ESObject> = { 'temperature': 35 };
      const result: ValidationResult = ServiceInvoker.validateParams(params, defs);
      expect(result.valid).assertFalse();
      expect(result.errors[0].message.indexOf('高于最大值') >= 0).assertTrue();
    });

    it('should_pass_range_value_at_boundary', 0, () => {
      const defs: ParamDef[] = [
        makeRangeParam('temperature', true, 16, 30),
      ];
      const paramsMin: Record<string, ESObject> = { 'temperature': 16 };
      const r1: ValidationResult = ServiceInvoker.validateParams(paramsMin, defs);
      expect(r1.valid).assertTrue();

      const paramsMax: Record<string, ESObject> = { 'temperature': 30 };
      const r2: ValidationResult = ServiceInvoker.validateParams(paramsMax, defs);
      expect(r2.valid).assertTrue();
    });

    it('should_fail_for_non_numeric_value_in_range', 0, () => {
      const defs: ParamDef[] = [
        makeRangeParam('temperature', true, 16, 30),
      ];
      const params: Record<string, ESObject> = { 'temperature': 'hot' as ESObject };
      const result: ValidationResult = ServiceInvoker.validateParams(params, defs);
      expect(result.valid).assertFalse();
      expect(result.errors[0].message.indexOf('数值类型') >= 0).assertTrue();
    });

    it('should_check_int_type_value', 0, () => {
      const defs: ParamDef[] = [
        makeIntParam('volume', true, 0, 100),
      ];
      const paramsGood: Record<string, ESObject> = { 'volume': 50 };
      const r1: ValidationResult = ServiceInvoker.validateParams(paramsGood, defs);
      expect(r1.valid).assertTrue();

      const paramsBad: Record<string, ESObject> = { 'volume': 'loud' as ESObject };
      const r2: ValidationResult = ServiceInvoker.validateParams(paramsBad, defs);
      expect(r2.valid).assertFalse();
    });

    // ---- 枚举检查 ----

    it('should_pass_for_valid_enum_value', 0, () => {
      const options: EnumOption[] = makeEnum([['cool', '制冷'], ['heat', '制热'], ['auto', '自动']]);
      const defs: ParamDef[] = [
        makeEnumParam('mode', true, options),
      ];
      const params: Record<string, ESObject> = { 'mode': 'cool' };
      const result: ValidationResult = ServiceInvoker.validateParams(params, defs);
      expect(result.valid).assertTrue();
    });

    it('should_fail_for_invalid_enum_value', 0, () => {
      const options: EnumOption[] = makeEnum([['cool', '制冷'], ['heat', '制热']]);
      const defs: ParamDef[] = [
        makeEnumParam('mode', true, options),
      ];
      const params: Record<string, ESObject> = { 'mode': 'invalid_mode' };
      const result: ValidationResult = ServiceInvoker.validateParams(params, defs);
      expect(result.valid).assertFalse();
      expect(result.errors[0].paramId).assertEqual('mode');
    });

    it('should_skip_enum_check_when_enumValues_empty', 0, () => {
      const empty: EnumOption[] = [];
      const defs: ParamDef[] = [
        makeEnumParam('mode', false, empty),
      ];
      const params: Record<string, ESObject> = { 'mode': 'anything' };
      const result: ValidationResult = ServiceInvoker.validateParams(params, defs);
      expect(result.valid).assertTrue();
    });

    // ---- 混合校验 ----

    it('should_validate_all_params_together', 0, () => {
      const modeOptions: EnumOption[] = makeEnum([['cool', '制冷'], ['heat', '制热'], ['auto', '自动']]);
      const defs: ParamDef[] = [
        makeParam('power', PropertyType.BOOL, true),
        makeEnumParam('mode', true, modeOptions),
        makeRangeParam('temperature', false, 16, 30),
        makeIntParam('fanSpeed', false, 0, 5),
      ];

      // 全部合法
      const good: Record<string, ESObject> = {
        'power': true,
        'mode': 'cool',
        'temperature': 26,
        'fanSpeed': 3,
      };
      const r1: ValidationResult = ServiceInvoker.validateParams(good, defs);
      expect(r1.valid).assertTrue();

      // 多个错误
      const bad: Record<string, ESObject> = {
        'mode': 'invalid',
        'temperature': 100,
        'fanSpeed': 'fast' as ESObject,
      };
      const r2: ValidationResult = ServiceInvoker.validateParams(bad, defs);
      expect(r2.valid).assertFalse();
      expect(r2.errors.length >= 3).assertTrue(); // 缺少power + mode枚举无效 + temperature超限 + fanSpeed非数值
    });

    // ---- 空参数 ----

    it('should_pass_on_empty_param_definitions', 0, () => {
      const empty: ParamDef[] = [];
      const params: Record<string, ESObject> = { 'anything': 'value' };
      const result: ValidationResult = ServiceInvoker.validateParams(params, empty);
      expect(result.valid).assertTrue();
    });
  });
}
