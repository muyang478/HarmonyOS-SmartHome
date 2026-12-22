// ============================================================
// common/thingmodel/ThingModelParser.ets
// TSL JSON 解析器 — 将 JSON 字符串解析为 ThingModelDef
//

//
// 核心职责:
//   1. JSON.parse + 必填字段校验
//   2. 解析 properties / services / events 子结构
//   3. 类型别名兼容 (boolean→bool, integer→int 等)
//   4. 读写权限别名兼容 (readonly→r, readwrite→rw 等)
//   5. 按类型附加约束字段 (enumValues, min/max/step/unit, maxLength/pattern)
//
// 使用方式:
//   const def = ThingModelParser.parse(tslJson);
// ============================================================

import {
  ThingModelDef,
  PropertyDef,
  ServiceDef,
  EventDef,
  PropertyType,
  EnumOption,
  ParamDef,
  EventFieldDef,
} from './ThingModelTypes';

/**
 * TSL 解析错误类
 *
 * 用于在 TSL JSON 格式不符合规范时提供明确的错误信息。
 */
export class TSLParseError extends Error {
  deviceType: string;

  constructor(deviceType: string, message: string) {
    super(`[TSL:${deviceType}] ${message}`);
    this.deviceType = deviceType;
    this.name = 'TSLParseError';
  }
}

/**
 * TSL JSON 解析器
 *
 * 纯逻辑层，不依赖 ArkUI 或平台 API，可进行本地单元测试。
 * ThingModelRegistry.registerFromJson() 内部委托本类完成解析。
 */
export class ThingModelParser {
  /**
   * 从 JSON 字符串解析物模型定义
   *
   * @param tslJson TSL JSON 字符串 (来自 rawfile 文件内容)
   * @returns 完整的 ThingModelDef
   * @throws TSLParseError 当 JSON 解析失败或缺少必填字段时
   */
  static parse(tslJson: string): ThingModelDef {
    let raw: ESObject;

    // 1. JSON 解析
    try {
      raw = JSON.parse(tslJson) as ESObject;
    } catch (err) {
      throw new TSLParseError('unknown', `JSON 解析失败: ${err}`);
    }

    // 2. 必填字段校验
    const deviceType = raw['deviceType'] as string;
    if (!deviceType || typeof deviceType !== 'string') {
      throw new TSLParseError('unknown', '缺少必填字段: deviceType');
    }

    const name = raw['name'] as string;
    if (!name || typeof name !== 'string') {
      throw new TSLParseError(deviceType, '缺少必填字段: name');
    }

    const icon = (raw['icon'] as string) || '📦';
    const version = (raw['version'] as string) || '1.0.0';

    // 3. 解析 properties / services / events 子结构
    const properties = ThingModelParser.parseProperties(deviceType, raw['properties'] as ESObject[]);
    const services = ThingModelParser.parseServices(deviceType, raw['services'] as ESObject[]);
    const events = ThingModelParser.parseEvents(deviceType, raw['events'] as ESObject[]);

    // 4. 构建 ThingModelDef
    const def: ThingModelDef = {
      deviceType: deviceType,
      name: name,
      icon: icon,
      version: version,
      properties: properties,
      services: services,
      events: events,
    };

    return def;
  }

  // ============================================================
  // 私有方法: TSL JSON 解析
  // ============================================================

  /**
   * 解析 properties 数组
   */
  private static parseProperties(deviceType: string, rawProps?: ESObject[]): PropertyDef[] {
    if (!rawProps || typeof rawProps.length !== 'number') {
      return [];
    }

    return rawProps.map((raw: ESObject, index: number): PropertyDef => {
      const id = raw['id'] as string;
      if (!id) {
        throw new TSLParseError(deviceType, `properties[${index}] 缺少必填字段: id`);
      }

      const name = (raw['name'] as string) || id;
      const typeStr = (raw['type'] as string) || 'string';

      // 校验 type 值合法性
      const type = ThingModelParser.parsePropertyType(deviceType, id, typeStr);
      const rw = ThingModelParser.parsePropertyRW(deviceType, id, raw['rw'] as string);

      const prop: PropertyDef = {
        id: id,
        name: name,
        type: type,
        rw: rw,
        defaultValue: raw['defaultValue'],
      };

      // 按类型附加约束字段
      ThingModelParser.attachTypedConstraints(prop, raw, deviceType);

      return prop;
    });
  }

  /**
   * 解析 services 数组
   */
  private static parseServices(deviceType: string, rawSvcs?: ESObject[]): ServiceDef[] {
    if (!rawSvcs || typeof rawSvcs.length !== 'number') {
      return [];
    }

    return rawSvcs.map((raw: ESObject, index: number): ServiceDef => {
      const id = raw['id'] as string;
      if (!id) {
        throw new TSLParseError(deviceType, `services[${index}] 缺少必填字段: id`);
      }

      const rawParams: ESObject[] = raw['params'] as ESObject[];
      const params: ParamDef[] = rawParams && typeof rawParams.length === 'number'
        ? rawParams.map((pRaw: ESObject): ParamDef => {
            const pId = pRaw['id'] as string;
            if (!pId) {
              throw new TSLParseError(deviceType, `service "${id}" 的 param 缺少 id`);
            }
            const pType = ThingModelParser.parsePropertyType(deviceType, pId, pRaw['type'] as string);
            return {
              id: pId,
              type: pType,
              required: (pRaw['required'] === true || pRaw['required'] === 'true'),
              defaultValue: pRaw['defaultValue'],
              min: pRaw['min'] as number | undefined,
              max: pRaw['max'] as number | undefined,
              step: pRaw['step'] as number | undefined,
              unit: pRaw['unit'] as string | undefined,
              enumValues: pRaw['enumValues'] as EnumOption[] | undefined,
            };
          })
        : [];

      return {
        id: id,
        name: (raw['name'] as string) || id,
        desc: (raw['desc'] as string) || '',
        params: params,
      };
    });
  }

  /**
   * 解析 events 数组
   */
  private static parseEvents(deviceType: string, rawEvents?: ESObject[]): EventDef[] {
    if (!rawEvents || typeof rawEvents.length !== 'number') {
      return [];
    }

    return rawEvents.map((raw: ESObject, index: number): EventDef => {
      const id = raw['id'] as string;
      if (!id) {
        throw new TSLParseError(deviceType, `events[${index}] 缺少必填字段: id`);
      }

      const rawFields: ESObject[] = raw['fields'] as ESObject[];
      const fields: EventFieldDef[] = rawFields && typeof rawFields.length === 'number'
        ? rawFields.map((fRaw: ESObject): EventFieldDef => ({
            id: (fRaw['id'] as string) || '',
            type: ThingModelParser.parsePropertyType(deviceType, fRaw['id'] as string, fRaw['type'] as string),
            desc: (fRaw['desc'] as string) || '',
          }))
        : [];

      return {
        id: id,
        name: (raw['name'] as string) || id,
        fields: fields,
      };
    });
  }

  /**
   * 将字符串转换为 PropertyType 枚举
   */
  private static parsePropertyType(deviceType: string, propId: string, typeStr: string): PropertyType {
    const validTypes: string[] = Object.values(PropertyType);
    if (validTypes.includes(typeStr)) {
      return typeStr as PropertyType;
    }

    // 兼容常见别名
    const aliasMap: Record<string, PropertyType> = {
      'boolean':      PropertyType.BOOL,
      'integer':      PropertyType.INT,
      'number':       PropertyType.FLOAT,
      'text':         PropertyType.STRING,
      'select':       PropertyType.ENUM,
      'slider':       PropertyType.RANGE,
    };

    if (aliasMap[typeStr]) {
      return aliasMap[typeStr];
    }

    throw new TSLParseError(
      deviceType,
      `属性 "${propId}" 的类型 "${typeStr}" 无效。有效值: ${validTypes.join(', ')}`
    );
  }

  /**
   * 将字符串转换为 PropertyRW
   */
  private static parsePropertyRW(deviceType: string, propId: string, rwStr: string): 'r' | 'rw' {
    if (rwStr === 'r' || rwStr === 'rw') {
      return rwStr;
    }

    // 兼容旧格式
    if (rwStr === 'readonly' || rwStr === 'read') {
      return 'r';
    }
    if (rwStr === 'readwrite' || rwStr === 'write') {
      return 'rw';
    }

    // 默认可读写
    console.warn(
      `[ThingModelParser] ${deviceType}.${propId}: 未知权限 "${rwStr}"，默认使用 "rw"`
    );
    return 'rw';
  }

  /**
   * 根据属性的 type 字段，从原始 JSON 中提取并附加类型专属约束
   */
  private static attachTypedConstraints(prop: PropertyDef, raw: ESObject, deviceType: string): void {
    switch (prop.type) {
      case PropertyType.ENUM:
        const rawEnums: ESObject[] = raw['enumValues'] as ESObject[];
        if (rawEnums && typeof rawEnums.length === 'number') {
          prop.enumValues = rawEnums.map((e: ESObject): EnumOption => ({
            value: (e['value'] as string) || '',
            label: (e['label'] as string) || (e['value'] as string) || '',
            icon: e['icon'] as string | undefined,
          }));
        }
        break;

      case PropertyType.RANGE:
      case PropertyType.INT:
      case PropertyType.FLOAT:
        if (raw['min'] !== undefined) {
          prop.min = raw['min'] as number;
        }
        if (raw['max'] !== undefined) {
          prop.max = raw['max'] as number;
        }
        if (raw['step'] !== undefined) {
          prop.step = raw['step'] as number;
        }
        if (raw['unit'] !== undefined) {
          prop.unit = raw['unit'] as string;
        }
        break;

      case PropertyType.STRING:
        if (raw['maxLength'] !== undefined) {
          prop.maxLength = raw['maxLength'] as number;
        }
        if (raw['pattern'] !== undefined) {
          prop.pattern = raw['pattern'] as string;
        }
        break;

      default:
        // bool 类型无额外约束
        break;
    }
  }
}
