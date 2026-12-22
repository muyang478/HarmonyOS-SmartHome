// ============================================================
// common/thingmodel/DeviceDetailHelper.ets
// 设备详情页纯逻辑辅助类 — 属性分组、服务匹配
//

//
// 纯逻辑层，不依赖 ArkUI，可进行本地单元测试。
// DeviceDetailPage (entry/pages/) 作为 @Component 调用本模块。
// ============================================================

import { PropertyDef, PropertyType, ServiceDef } from './ThingModelTypes';

/**
 * 属性分组结果
 *
 * DeviceDetailPage 根据此结构按分组渲染属性面板。
 */
export interface PropertyGroups {
  /** 布尔属性 (开关控制组) */
  boolGroup: PropertyDef[];
  /** 枚举属性 (模式设置组) */
  enumGroup: PropertyDef[];
  /** 范围/整数/浮点属性 (参数调节组) */
  rangeGroup: PropertyDef[];
  /** 只读属性 (实时数据组) */
  readonlyGroup: PropertyDef[];
}

/**
 * 分组标签
 */
export class GroupLabels {
  static readonly BOOL: string = '控制开关';
  static readonly ENUM: string = '其它设置';
  static readonly RANGE: string = '参数调节';
  static readonly READONLY: string = '实时数据';
}

/**
 * 属性覆盖值（用于 buildServiceParams 优先级覆盖）
 */
export interface PropertyOverride {
  propId: string;
  value: ESObject;
}

/**
 * 设备详情辅助类
 *
 * 提供纯函数用于：
 *   - 按类型分组属性定义
 *   - 查找属性对应的服务定义
 *   - 构建服务调用参数
 */
export class DeviceDetailHelper {

  /**
   * 按类型将属性定义分组
   *
   * 分组规则：
   *   rw='r'            → readonlyGroup (实时数据)
   *   type=bool         → boolGroup (开关控制)
   *   type=enum         → enumGroup (模式设置)
   *   type=range/int/float → rangeGroup (参数调节)
   *   type=string        → rangeGroup (参数调节)
   *
   * @param defs 属性定义列表
   * @returns PropertyGroups 分组结果
   */
  static groupProperties(defs: PropertyDef[]): PropertyGroups {
    const groups: PropertyGroups = {
      boolGroup: [],
      enumGroup: [],
      rangeGroup: [],
      readonlyGroup: [],
    };

    for (const def of defs) {
      // 只读优先
      if (def.rw === 'r') {
        groups.readonlyGroup.push(def);
        continue;
      }

      switch (def.type) {
        case PropertyType.BOOL:
          groups.boolGroup.push(def);
          break;

        case PropertyType.ENUM:
          groups.enumGroup.push(def);
          break;

        case PropertyType.RANGE:
        case PropertyType.INT:
        case PropertyType.FLOAT:
        case PropertyType.STRING:
          groups.rangeGroup.push(def);
          break;

        default:
          // 未知类型放入参数调节组
          groups.rangeGroup.push(def);
          break;
      }
    }

    return groups;
  }

  /**
   * 查找变更属性对应的服务定义
   *
   * 在 services 列表中搜索第一个 params 中包含该 propId 的服务。
   *
   * @param propId   属性标识 (PropertyDef.id)
   * @param services 服务定义列表
   * @returns 匹配的 ServiceDef；未找到返回 undefined
   */
  static findServiceForProperty(propId: string, services: ServiceDef[]): ServiceDef | undefined {
    for (const svc of services) {
      for (const param of svc.params) {
        if (param.id === propId) {
          return svc;
        }
      }
    }
    return undefined;
  }

  /**
   * 从 PropertyBag 构建服务调用参数
   *
   * 将服务定义中的参数名列表映射到 propertyValues 中对应的值。
   *
   * @param service  服务定义
   * @param values   属性值映射: propId → value
   * @param override 额外覆盖值 (用户刚变更的属性值，优先级最高)
   * @returns params 对象，如 { powerState: true, mode: 'cool' }
   */
  static buildServiceParams(
    service: ServiceDef,
    values: Map<string, ESObject>,
    override?: PropertyOverride
  ): Record<string, ESObject> {
    const params: Record<string, ESObject> = {};

    for (const paramDef of service.params) {
      if (override && paramDef.id === override.propId) {
        params[paramDef.id] = override.value;
      } else if (values.has(paramDef.id)) {
        params[paramDef.id] = values.get(paramDef.id)!;
      }
    }

    return params;
  }
}
