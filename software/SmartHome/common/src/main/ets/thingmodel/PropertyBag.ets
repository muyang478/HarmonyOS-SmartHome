// ============================================================
// common/thingmodel/PropertyBag.ets
// 属性状态快照（可观察）—— ViewModel 与 View 的状态桥梁
//

//
// 核心职责:
//   1. 维护单个设备所有属性的当前值快照
//   2. 使用 @Observed 装饰器确保值变更自动触发 UI 刷新
//   3. 提供批量更新接口，对接 WSS 推送状态
//   4. 提供 buildCommandParams() 用于构造 HTTP 控制指令参数
//
// 数据流:
//   WSS 推送 → EventHub → DeviceViewModel → PropertyBag.batchUpdate() → UI 刷新
//   用户操作 → PropertyBag.set() → DeviceViewModel.sendAction() → HTTP POST
// ============================================================

import { PropertyDef, PropertyType } from './ThingModelTypes';
import { Logger } from '../utils/Logger';

const TAG = 'PropertyBag';

/**
 * 属性状态快照
 *
 * 每台设备对应一个 PropertyBag 实例，由 DeviceViewModel 创建并管理。
 * View 层通过 @Link 或 @ObjectLink 绑定 PropertyBag，
 * 当 WSS 推送触发 batchUpdate() 时，@Observed 机制自动驱动 UI 局部刷新。
 *
 * 使用方式:
 *   const bag = new PropertyBag();
 *   bag.init(tslDef.properties, device.state);
 *   bag.set('powerState', true);         // 用户操作 → 乐观更新
 *   bag.batchUpdate({ temperature: 26 }); // WSS 推送 → 批量合并
 */
@Observed
export class PropertyBag {
  /**
   * 属性当前值映射: propId → value
   *
   * key: 属性标识 (camelCase)，如 "powerState"、"temperature"
   * value: 属性当前值，类型随 PropertyType 变化
   */
  @Track private values: Map<string, ESObject> = new Map();

  /**
   * 属性定义映射: propId → PropertyDef
   *
   * 用于 UI 层在渲染时获取类型、枚举选项、单位等元数据。
   */
  @Track private definitions: Map<string, PropertyDef> = new Map();

  /**
   * 变更版本号（@Track 装饰）
   *
   * 每次 set / batchUpdate / init / reset 后自增，
   * 触发 @ObjectLink 绑定的子组件（ComponentFactory 等）重新渲染。
   * 解决 ArkUI V1 中 @Observed 无法检测 Map 内部 mutation 的问题。
   */
  @Track version: number = 0;

  /**
   * 初始化属性袋
   *
   * 从 TSL 属性定义 + 网关返回的初始状态值构建完整的属性快照。
   * 通常在以下时机调用:
   *   - INITIAL_SYNC 后批量创建所有设备的 PropertyBag
   *   - DEVICE_REGISTERED 后为新设备创建 PropertyBag
   *   - HTTP GET /api/v1/devices 返回后初始化
   *
   * @param defs            TSL 属性定义列表
   * @param initialValues   初始状态值 (来自网关)，key 为 camelCase
   */
  init(defs: PropertyDef[], initialValues?: Record<string, ESObject>): void {
    this.values.clear();
    this.definitions.clear();

    for (const def of defs) {
      this.definitions.set(def.id, def);

      // 优先使用网关返回值，其次使用 TSL 默认值
      const raw: ESObject = (initialValues && initialValues[def.id] !== undefined)
        ? initialValues[def.id]
        : (def.defaultValue !== undefined ? def.defaultValue : this.getDefaultForType(def.type));
      this.values.set(def.id, this.normalizeValue(def, raw));
    }
    this.version++;
  }

  /**
   * 获取属性当前值
   *
   * @param propId 属性标识 (camelCase)
   * @returns 属性当前值；未定义的属性返回 undefined
   *
   * 示例:
   *   const isOn = bag.get<boolean>('powerState');
   *   const temp = bag.get<number>('temperature');
   */
  get<T extends ESObject>(propId: string): T {
    return this.values.get(propId) as T;
  }

  /**
   * 设置属性值（立即生效，触发 UI 刷新）
   *
   * 通常在用户操作 UI 组件时调用（乐观更新），
   * 同时 ViewModel 会通过 HTTP POST 下发指令至网关。
   *
   * @param propId 属性标识
   * @param value  新值
   *
   * 示例:
   *   bag.set('powerState', true);
   *   bag.set('mode', 'cool');
   */
  set(propId: string, value: ESObject): void {
    if (!this.definitions.has(propId)) {
      Logger.warn(TAG, `set: 未定义的属性 "${propId}"`);
      return;
    }
    const def = this.definitions.get(propId)!;
    this.values.set(propId, this.normalizeValue(def, value));
    this.version++;
  }

  /**
   * 批量更新（来自网关全量状态同步或 WSS 推送）
   *
   * 与 set() 的区别:
   *   - set() 用于用户单次操作
   *   - batchUpdate() 用于外部数据源批量合并
   *
   * @param state 状态对象，key 为 camelCase，如 { powerState: 1, temperature: 26 }
   *
   * 示例:
   *   bag.batchUpdate({ powerState: 1, autoMode: false, pirTriggered: false });
   */
  batchUpdate(state: Record<string, ESObject>): void {
    const keys: string[] = Object.keys(state);
    for (const key of keys) {
      if (this.definitions.has(key)) {
        const def = this.definitions.get(key)!;
        this.values.set(key, this.normalizeValue(def, state[key]));
      }
      // 跳过未在 TSL 中定义的未知字段
    }
    this.version++;
  }

  /**
   * 根据属性定义对值进行类型归一化
   *
   * 网关/设备端传递的 bool 类型值可能是整数 0/1，
   * 需要转换为 JavaScript boolean，确保 UI 中 === true 比较正确。
   */
  private normalizeValue(def: PropertyDef, value: ESObject): ESObject {
    if (def.type === PropertyType.BOOL && typeof value === 'number') {
      return value !== 0;
    }
    return value;
  }

  /**
   * 构建 HTTP 请求的 params 对象
   *
   * 从 PropertyBag 中提取指定属性的当前值，
   * 用于构造 POST /api/v1/devices/{deviceId}/action 的请求体。
   *
   * @param changedKeys 变更的属性标识列表
   * @returns params 对象
   *
   * 示例:
   *   const params = bag.buildCommandParams(['powerState', 'mode', 'temperature']);
   *   // → { powerState: 1, mode: 'cool', temperature: 26 }
   */
  buildCommandParams(changedKeys: string[]): Record<string, ESObject> {
    const params: Record<string, ESObject> = {};
    for (const key of changedKeys) {
      if (this.values.has(key)) {
        params[key] = this.values.get(key)!;
      }
    }
    return params;
  }

  /**
   * 导出为纯 JavaScript 对象（用于序列化/调试）
   *
   * @returns 包含所有属性当前值的普通对象
   */
  toObject(): Record<string, ESObject> {
    const obj: Record<string, ESObject> = {};
    this.values.forEach((value: ESObject, key: string) => {
      obj[key] = value;
    });
    return obj;
  }

  /**
   * 获取属性定义（供 UI 组件渲染判断类型）
   *
   * @param propId 属性标识
   * @returns PropertyDef；未找到返回 undefined
   */
  getDef(propId: string): PropertyDef | undefined {
    return this.definitions.get(propId);
  }

  /**
   * 获取所有属性定义列表
   *
   * 供 ComponentFactory / PropertyRenderer 遍历渲染。
   *
   * @returns 属性定义数组
   */
  getAllDefs(): PropertyDef[] {
    const result: PropertyDef[] = [];
    this.definitions.forEach((def: PropertyDef) => {
      result.push(def);
    });
    return result;
  }

  /**
   * 判断属性是否已定义
   *
   * @param propId 属性标识
   */
  hasKey(propId: string): boolean {
    return this.definitions.has(propId);
  }

  /**
   * 获取所有属性 ID 列表
   */
  getKeys(): string[] {
    const result: string[] = [];
    this.values.forEach((_: ESObject, key: string) => {
      result.push(key);
    });
    return result;
  }

  /**
   * 获取已定义的属性数量
   */
  getCount(): number {
    return this.definitions.size;
  }

  /**
   * 重置属性袋（清空所有数据和定义）
   */
  reset(): void {
    this.values.clear();
    this.definitions.clear();
    this.version++;
  }

  // ============================================================
  // 私有方法
  // ============================================================

  /**
   * 根据属性类型返回合理的默认值
   *
   * 当 TSL 中未指定 defaultValue 且网关也未提供初始值时使用。
   */
  private getDefaultForType(type: PropertyType): ESObject {
    switch (type) {
      case PropertyType.BOOL:
        return false;
      case PropertyType.INT:
      case PropertyType.FLOAT:
      case PropertyType.RANGE:
        return 0;
      case PropertyType.STRING:
      case PropertyType.ENUM:
        return '';
      default:
        return '';
    }
  }
}
