// ============================================================
// common/thingmodel/ThingModelRegistry.ets
// 物模型注册中心 —— 单例模式
//

//
// 核心职责:
//   1. 维护 deviceType → ThingModelDef 的映射表
//   2. TSL JSON 解析委托给 ThingModelParser (registerFromJson)
//   3. 提供按类型查询属性/服务/事件的快捷方法
//   4. 提供未知设备类型的兜底模型 (unknown)
//
// 与 Web 版 DeviceRegistry (app.js) 的设计模式一脉相承，
// 但升级为数据驱动: 注册中心持有 TSL 描述文件而非渲染函数。
// ============================================================

import {
  ThingModelDef,
  PropertyDef,
  ServiceDef,
  EventDef,
  PropertyType,
} from './ThingModelTypes';
import { ThingModelParser, TSLParseError } from './ThingModelParser';

export { TSLParseError };

/**
 * 物模型注册中心
 *
 * 全局单例，在 EntryAbility.onCreate() 中初始化。
 * 通过 loadAllFromRawfile() 批量加载 rawfile/tsl/ 下的所有 JSON 文件。
 *
 * 使用方式:
 *   const registry = ThingModelRegistry.getInstance();
 *   registry.registerFromJson(jsonStr);
 *   const model = registry.getModel('light');
 */
export class ThingModelRegistry {
  private static instance: ThingModelRegistry;

  /**
   * 核心映射表: deviceType → ThingModelDef
   *
   * key:   设备类型标识 (如 "light"、"air_conditioner")
   * value: 完整的物模型定义 (属性 + 服务 + 事件)
   */
  private registry: Map<string, ThingModelDef> = new Map();

  /**
   * 是否已初始化 (至少加载了一个模型)
   */
  private initialized: boolean = false;

  private constructor() {
    // 私有构造函数: 确保单例
  }

  /**
   * 获取注册中心单例
   *
   * 首次调用时自动创建实例。
   */
  static getInstance(): ThingModelRegistry {
    if (!ThingModelRegistry.instance) {
      ThingModelRegistry.instance = new ThingModelRegistry();
    }
    return ThingModelRegistry.instance;
  }

  // ============================================================
  // 注册方法
  // ============================================================

  /**
   * 从 JSON 字符串解析并注册物模型
   *
   * 解析工作委托给 ThingModelParser.parse()。
   *
   * @param tslJson TSL JSON 字符串 (来自 rawfile 文件内容)
   * @throws TSLParseError 当 JSON 解析失败或缺少必填字段时
   */
  registerFromJson(tslJson: string): void {
    const def = ThingModelParser.parse(tslJson);
    this.register(def);
  }

  /**
   * 直接注册已构建好的 ThingModelDef 实例
   */
  register(def: ThingModelDef): void {
    this.registry.set(def.deviceType, def);
    this.initialized = true;
    console.info(`[ThingModelRegistry] 已注册物模型: ${def.deviceType} (${def.name})`);
  }

  // ============================================================
  // 查询方法
  // ============================================================

  /**
   * 获取指定设备类型的物模型定义
   *
   * @param deviceType 设备类型标识
   * @returns 物模型定义；若未找到则返回兜底模型 (unknown)
   */
  getModel(deviceType: string): ThingModelDef {
    const model = this.registry.get(deviceType);
    if (model) {
      return model;
    }
    return this.registry.get('unknown') || this.createFallbackModel(deviceType);
  }

  /**
   * 获取所有已注册的设备类型标识列表
   */
  getAllTypes(): string[] {
    const result: string[] = [];
    this.registry.forEach((_: ThingModelDef, key: string) => {
      result.push(key);
    });
    return result;
  }

  /**
   * 获取指定设备的属性定义列表 (快捷方法)
   *
   * @param deviceType 设备类型标识
   * @returns 属性定义数组；未找到则返回空数组
   */
  getProperties(deviceType: string): PropertyDef[] {
    return this.getModel(deviceType).properties;
  }

  /**
   * 获取指定设备的服务定义列表 (快捷方法)
   *
   * @param deviceType 设备类型标识
   * @returns 服务定义数组；未找到则返回空数组
   */
  getServices(deviceType: string): ServiceDef[] {
    return this.getModel(deviceType).services;
  }

  /**
   * 获取指定设备的事件定义列表 (快捷方法)
   *
   * @param deviceType 设备类型标识
   * @returns 事件定义数组；未找到则返回空数组
   */
  getEvents(deviceType: string): EventDef[] {
    return this.getModel(deviceType).events;
  }

  /**
   * 根据属性 ID 查找单个属性定义
   *
   * @param deviceType 设备类型标识
   * @param propId 属性标识 (如 "powerState")
   * @returns 属性定义，未找到返回 undefined
   */
  getPropertyDef(deviceType: string, propId: string): PropertyDef | undefined {
    const props = this.getProperties(deviceType);
    return props.find((p: PropertyDef) => p.id === propId);
  }

  /**
   * 根据服务 ID 查找单个服务定义
   *
   * @param deviceType 设备类型标识
   * @param serviceId 服务标识 (如 "set_power")
   * @returns 服务定义，未找到返回 undefined
   */
  getServiceDef(deviceType: string, serviceId: string): ServiceDef | undefined {
    const services = this.getServices(deviceType);
    return services.find((s: ServiceDef) => s.id === serviceId);
  }

  /**
   * 判断设备类型是否已注册
   */
  hasType(deviceType: string): boolean {
    return this.registry.has(deviceType);
  }

  /**
   * 注册中心是否已初始化
   */
  isInitialized(): boolean {
    return this.initialized;
  }

  /**
   * 获取已注册设备类型数量
   */
  getRegisteredCount(): number {
    return this.registry.size;
  }

  // ============================================================
  // 私有方法: 兜底模型
  // ============================================================

  /**
   * 为未知设备类型创建兜底模型
   *
   * 当调用 getModel() 时设备类型不在注册表中，返回此兜底模型。
   * 确保 UI 层始终有物模型可用，不会因缺模型而崩溃。
   */
  private createFallbackModel(deviceType: string): ThingModelDef {
    return {
      deviceType: deviceType,
      name: `未知设备 (${deviceType})`,
      icon: '📦',
      version: '0.0.0',
      properties: [],
      services: [],
      events: [
        {
          id: 'DEVICE_STATE_CHANGED',
          name: '状态变更',
          fields: [],
        },
        {
          id: 'DEVICE_STATUS_CHANGED',
          name: '上下线',
          fields: [
            { id: 'online', type: PropertyType.BOOL, desc: '在线状态' },
          ],
        },
      ],
    };
  }
}
