// ============================================================
// common/utils/EventHub.ets
// 应用内事件总线 (发布/订阅模式)
//

//
// 用于跨模块解耦通信:
//   - WSS 事件分发 → ViewModel 状态更新 → PropertyBag → UI 刷新
//   - 全局 Toast 提示
//   - 网关发现通知
//
// 数据流:
//   WebSocketService → WSSEventHandler → EventHub.emit(event, data)
//     → DeviceViewModel 订阅 → PropertyBag.batchUpdate() → UI 自动刷新
// ============================================================

import { Logger } from './Logger';
import { DeviceInfo } from '../network/NetworkTypes';

// ============================================================
// 事件名称常量 —— 全局事件命名空间
//
// 使用方式:
//   EventHub.getInstance().on(DeviceEvents.STATE_CHANGED, callback);
//   EventHub.getInstance().emit(DeviceEvents.STATE_CHANGED, data);
// ============================================================

/**
 * 设备相关事件名
 */
export class DeviceEvents {
  /** WSS 连接建立后网关推送全量设备列表 */
  static readonly INITIAL_SYNC   = 'device:initial_sync';
  /** 设备状态变更 (传感器数据 / 开关状态 / 属性变化) */
  static readonly STATE_CHANGED  = 'device:state_changed';
  /** 设备上下线通知 */
  static readonly STATUS_CHANGED = 'device:status_changed';
  /** 新设备注册通知 */
  static readonly REGISTERED     = 'device:registered';
  /** 设备删除通知 */
  static readonly REMOVED        = 'device:removed';
  /** 设备信息更新通知（displayName / room 等） */
  static readonly UPDATED        = 'device:updated';
  /** 设备列表变更通知（ViewModel 完成状态处理后触发，供 UI 层刷新统计与列表。
   *  消除 Index 与 ViewModel 双重订阅同一事件时的回调时序竞态。 */
  static readonly DEVICE_LIST_CHANGED = 'device:list_changed';
}

/**
 * 网关相关事件名
 */
export class GatewayEvents {
  /** 局域网发现网关 */
  static readonly DISCOVERED = 'gateway:discovered';
  /** 未发现网关 (超时) */
  static readonly NOT_FOUND  = 'gateway:not_found';
}

/**
 * 全局通知事件名
 */
export class GlobalEvents {
  /** 全局 Toast 提示 */
  static readonly TOAST         = 'global:toast';
  /** 全局错误通知 */
  static readonly ERROR         = 'global:error';
  /** WSS 连接状态变更 */
  static readonly CONNECTION    = 'global:connection';
}

/**
 * 云端模式事件名
 */
export class CloudEvents {
  /** 网络模式变更 (LAN_PREFERRED / CLOUD_ACTIVE / OFFLINE / PROBING_CLOUD) */
  static readonly NETWORK_MODE_CHANGED = 'cloud:network_mode_changed';
}

// ============================================================
// 事件数据类型定义
// ============================================================

/**
 * device:state_changed 事件负载
 */
export interface DeviceStateChangedData {
  deviceId: string;
  state: Record<string, ESObject>;
  updateTime?: number;
}

/**
 * device:status_changed 事件负载
 */
export interface DeviceStatusChangedData {
  deviceId: string;
  online: boolean;
  reason?: string;
  updateTime?: number;
}

/**
 * device:initial_sync 事件负载
 */
export interface DeviceInitialSyncData {
  devices: DeviceInfo[];
}

/**
 * device:registered 事件负载
 */
export interface DeviceRegisteredData {
  deviceId: string;
}

/**
 * device:removed 事件负载
 */
export interface DeviceRemovedData {
  deviceId: string;
}

/**
 * device:updated 事件负载
 */
export interface DeviceUpdatedData {
  deviceId: string;
  displayName?: string;
  room?: string;
}

/**
 * global:toast 事件负载
 */
export interface ToastData {
  type: 'info' | 'warn' | 'error' | 'success';
  message: string;
  duration?: number;
}

/**
 * global:error 事件负载
 */
export interface GlobalErrorData {
  code: number;
  message: string;
  source?: string;
}

/**
 * gateway:discovered 事件负载
 */
export interface GatewayDiscoveredData {
  host: string;
  baseUrl: string;
  wssUrl: string;
}

/**
 * cloud:network_mode_changed 事件负载
 */
export interface CloudNetworkModeChangedData {
  mode: string;
  previousMode: string;
}

// ============================================================
// 回调类型
// ============================================================

type EventCallback = (data: ESObject) => void;

// ============================================================
// EventHub 主类
// ============================================================

export class EventHub {
  private static instance: EventHub;

  /**
   * 事件监听器映射: eventName → Set<callback>
   */
  private listeners: Map<string, Set<EventCallback>> = new Map();

  /**
   * 一次性监听器映射: eventName → Set<callback>
   * 触发一次后自动取消订阅
   */
  private onceListeners: Map<string, Set<EventCallback>> = new Map();

  private constructor() {
    // 私有构造函数，确保单例
  }

  // ============================================================
  // 单例
  // ============================================================

  static getInstance(): EventHub {
    if (!EventHub.instance) {
      EventHub.instance = new EventHub();
    }
    return EventHub.instance;
  }

  // ============================================================
  // 订阅管理
  // ============================================================

  /**
   * 订阅事件（持续监听）
   *
   * @param event    事件名，推荐使用 DeviceEvents / GatewayEvents / GlobalEvents 常量
   * @param callback 回调函数，接收事件数据
   *
   * 示例:
   *   EventHub.getInstance().on(DeviceEvents.STATE_CHANGED, (data) => {
   *     // 更新 PropertyBag
   *   });
   */
  on(event: string, callback: EventCallback): void {
    if (!this.listeners.has(event)) {
      this.listeners.set(event, new Set());
    }
    this.listeners.get(event)!.add(callback);
  }

  /**
   * 订阅事件（仅触发一次，之后自动取消订阅）
   *
   * 适用于一次性事件，如 INITIAL_SYNC 后的初始化完成通知。
   *
   * @param event    事件名
   * @param callback 回调函数
   *
   * 示例:
   *   EventHub.getInstance().once(DeviceEvents.INITIAL_SYNC, (data) => {
   *     console.log('首次同步完成');
   *   });
   */
  once(event: string, callback: EventCallback): void {
    if (!this.onceListeners.has(event)) {
      this.onceListeners.set(event, new Set());
    }
    this.onceListeners.get(event)!.add(callback);
  }

  /**
   * 取消订阅
   *
   * @param event    事件名
   * @param callback 回调函数（可选，不传则取消该事件的所有订阅（含 once））
   */
  off(event: string, callback?: EventCallback): void {
    if (callback) {
      // 取消指定回调
      this.listeners.get(event)?.delete(callback);
      this.onceListeners.get(event)?.delete(callback);
    } else {
      // 取消该事件所有订阅
      this.listeners.get(event)?.clear();
      this.onceListeners.get(event)?.clear();
    }
  }

  // ============================================================
  // 事件发布
  // ============================================================

  /**
   * 发布事件
   *
   * 通知所有订阅了该事件的监听器（含 once 监听器），
   * 单个回调抛出异常不会影响其他监听器的执行。
   *
   * @param event 事件名
   * @param data  事件数据
   *
   * 示例:
   *   EventHub.getInstance().emit(DeviceEvents.STATE_CHANGED, {
   *     deviceId: 'light_01',
   *     state: { powerState: 1 }
   *   });
   */
  emit(event: string, data: ESObject): void {
    let hasListener = false;

    // 1. 通知持续监听器
    const subs = this.listeners.get(event);
    if (subs && subs.size > 0) {
      hasListener = true;
      subs.forEach((cb: EventCallback) => {
        try {
          cb(data);
        } catch (err) {
          Logger.error('EventHub', '回调异常');
        }
      });
    }

    // 2. 通知一次性监听器（触发后自动移除）
    const onceSubs = this.onceListeners.get(event);
    if (onceSubs && onceSubs.size > 0) {
      hasListener = true;
      onceSubs.forEach((cb: EventCallback) => {
        try {
          cb(data);
        } catch (err) {
          Logger.error('EventHub', 'once 回调异常');
        }
      });
      onceSubs.clear(); // 全部清除
    }

    if (!hasListener) {
      Logger.debug('EventHub', `emit "${event}" 无监听者`);
    } else {
      Logger.debug('EventHub', `emit: ${event}`);
    }
  }

  // ============================================================
  // 查询与清理
  // ============================================================

  /**
   * 获取指定事件的监听器数量
   *
   * @param event 事件名
   * @returns 持续监听器 + once 监听器的总数
   */
  listenerCount(event: string): number {
    const regular = this.listeners.get(event)?.size || 0;
    const once = this.onceListeners.get(event)?.size || 0;
    return regular + once;
  }

  /**
   * 判断指定事件是否有监听器
   */
  hasListener(event: string): boolean {
    return this.listenerCount(event) > 0;
  }

  /**
   * 清空所有订阅（含 once）
   *
   * 通常在应用退出或重置状态时调用。
   */
  clear(): void {
    this.listeners.clear();
    this.onceListeners.clear();
  }

  /**
   * 清空指定事件的所有订阅
   */
  clearEvent(event: string): void {
    this.listeners.get(event)?.clear();
    this.onceListeners.get(event)?.clear();
  }
}
