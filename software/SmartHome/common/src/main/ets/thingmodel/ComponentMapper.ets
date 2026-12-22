// ============================================================
// common/thingmodel/ComponentMapper.ets
// 组件映射器 — PropertyType → 组件类型、显示值格式化
//

//
// 纯逻辑层，不依赖 ArkUI，可进行本地单元测试。
// ComponentFactory (entry/components/) 作为 @Component 壳调用本模块。
// ============================================================

import { PropertyDef, PropertyType, EnumOption } from './ThingModelTypes';

/**
 * 组件类型常量
 *
 * ComponentFactory 根据此常量决定渲染哪种 ArkUI 组件。
 */
export enum ComponentType {
  TOGGLE       = 'toggle',        // bool → Toggle 开关
  SEGMENT      = 'segment',       // enum (≤3) → 分段按钮组
  SELECT       = 'select',        // enum (>3) → 下拉 Select
  SLIDER       = 'slider',        // range → Slider + 数值标签
  STEPPER      = 'stepper',       // int → Stepper 步进器
  TEXT_INPUT   = 'text_input',    // string / float → TextInput
  READONLY     = 'readonly',      // rw='r' → 只读展示
}

/** 分段按钮阈值：enum 选项数 ≤ 此值使用分段按钮，否则使用 Select */
const SEGMENT_MAX_OPTIONS: number = 3;

/**
 * 组件映射器
 *
 * 提供一组纯函数，根据 PropertyDef 确定：
 *   - 应渲染哪种组件类型
 *   - 如何格式化显示值（枚举→中文、布尔→开/关）
 *   - 温度/湿度特殊颜色
 */
export class ComponentMapper {
  /**
   * 根据属性定义确定应使用的组件类型
   *
   * 映射规则：
   *   rw='r'            → READONLY
   *   type=bool         → TOGGLE
   *   type=enum + ≤3    → SEGMENT
   *   type=enum + >3    → SELECT
   *   type=range        → SLIDER
   *   type=int          → STEPPER
   *   type=float/string → TEXT_INPUT
   */
  static getComponentType(def: PropertyDef): ComponentType {
    if (def.rw === 'r') {
      return ComponentType.READONLY;
    }

    switch (def.type) {
      case PropertyType.BOOL:
        return ComponentType.TOGGLE;

      case PropertyType.ENUM:
        // forceSegment 允许跳过阈值限制（如 AC 模式 5 选项仍用按钮组）
        if (def.forceSegment) {
          return ComponentType.SEGMENT;
        }
        return ComponentMapper.shouldUseSegment(def.enumValues)
          ? ComponentType.SEGMENT
          : ComponentType.SELECT;

      case PropertyType.RANGE:
        return ComponentType.SLIDER;

      case PropertyType.INT:
        return ComponentType.STEPPER;

      case PropertyType.FLOAT:
      case PropertyType.STRING:
        return ComponentType.TEXT_INPUT;

      default:
        return ComponentType.READONLY;
    }
  }

  /**
   * 判断枚举属性是否应使用分段按钮组（而非下拉 Select）
   *
   * 规则：有枚举选项 且 选项数 ≤ 3
   */
  static shouldUseSegment(enumValues?: EnumOption[]): boolean {
    return enumValues !== undefined && enumValues.length > 0 && enumValues.length <= SEGMENT_MAX_OPTIONS;
  }

  /**
   * 格式化属性值用于显示
   *
   *   - ENUM:  查找 label，找不到则返回原值字符串
   *   - BOOL:  true→"开", false→"关"
   *   - 其他:   直接转字符串，null/undefined → "--"
   */
  static formatValue(value: ESObject, def: PropertyDef): string {
    if (value === undefined || value === null) {
      return '--';
    }

    if (def.type === PropertyType.ENUM && def.enumValues) {
      const option: EnumOption | undefined = def.enumValues.find(o => o.value === value);
      return option ? option.label : String(value);
    }

    if (def.type === PropertyType.BOOL) {
      return value ? '开' : '关';
    }

    return String(value);
  }

  /**
   * 根据属性 ID 和值决定显示颜色
   *
   *   temperature > 28 → 红色 (#FF4444)
   *   temperature < 18 → 蓝色 (#4488FF)
   *   humidity    > 80 → 红色
   *   humidity    < 30 → 蓝色
   *   其他              → 默认深灰 (#333333)
   */
  static getDisplayColor(propId: string, value: ESObject): string {
    if (propId === 'temperature') {
      const temp: number = Number(value);
      if (!isNaN(temp)) {
        if (temp > 28) return '#FF4444';
        if (temp < 18) return '#4488FF';
      }
    }

    if (propId === 'humidity') {
      const hum: number = Number(value);
      if (!isNaN(hum)) {
        if (hum > 80) return '#FF4444';
        if (hum < 30) return '#4488FF';
      }
    }

    return '#333333';
  }
}
