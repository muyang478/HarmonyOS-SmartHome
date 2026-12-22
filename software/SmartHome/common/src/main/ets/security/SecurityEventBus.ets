// ============================================================
// common/security/SecurityEventBus.ets
// 安全事件总线 —— 发布/订阅 + 缓冲区（可选模块）
//

//
// 核心职责:
//   1. 提供安全事件的发布/订阅机制
//   2. 内存中保留最近 100 条日志缓冲区
//   3. 静默降级: 未初始化时所有 publish() 调用零开销
//
// 设计原则:
//   - 零依赖: 不依赖任何 ViewModel 或 UI 组件
//   - 静默降级: 核心模块无需检查总线是否初始化
//   - 缓冲区管理: 保留最近 100 条，防止无限增长
//
// 使用方式:
//   // 初始化 (EntryAbility 中按需调用)
//   SecurityEventBus.init();
//
//   // 核心模块中发布事件 (仅一行调用)
//   SecurityEventBus.publish({
//     type: SecurityEventType.CERT_LOADED,
//     level: LogLevel.INFO,
//     message: 'CA 根证书加载成功',
//     timestamp: Date.now(),
//   });
//
//   // 订阅安全事件 (SecurityLogWindow 中调用)
//   const bus = SecurityEventBus.getInstance();
//   if (bus) { bus.subscribe(callback); }
// ============================================================

import { SecurityLogEntry } from './SecurityLogEntry';
import { Logger } from '../utils/Logger';

const TAG = 'SecurityEventBus';

type SecurityEventCallback = (entry: SecurityLogEntry) => void;

export class SecurityEventBus {
  private static instance: SecurityEventBus | null = null;

  private listeners: Set<SecurityEventCallback> = new Set();
  private logBuffer: SecurityLogEntry[] = [];
  private maxBufferSize: number = 100;
  private enabled: boolean = true;

  private constructor() {
    // 私有构造函数，通过 init() 创建
  }

  /**
   * 初始化安全事件总线（在 EntryAbility 中按需调用）
   *
   * 不调用此方法则安全可视化完全关闭。
   * 核心模块中所有 publish() 调用静默返回，零开销。
   */
  static init(): SecurityEventBus {
    if (!SecurityEventBus.instance) {
      SecurityEventBus.instance = new SecurityEventBus();
      Logger.info(TAG, '安全事件总线已初始化');
    }
    return SecurityEventBus.instance;
  }

  /**
   * 获取单例（可能返回 null，表示可视化模块未启用）
   */
  static getInstance(): SecurityEventBus | null {
    return SecurityEventBus.instance;
  }

  /**
   * 发布安全事件（核心模块调用的唯一入口）
   *
   * 即使总线未初始化也不会抛异常——instance === null 时静默返回。
   */
  static publish(entry: SecurityLogEntry): void {
    const bus = SecurityEventBus.instance;
    if (!bus || !bus.enabled) {
      return;
    }

    // 写入缓冲区（最新在前）
    bus.logBuffer.unshift(entry);
    if (bus.logBuffer.length > bus.maxBufferSize) {
      bus.logBuffer.pop();
    }

    // 通知所有订阅者
    bus.listeners.forEach((cb: SecurityEventCallback) => {
      try {
        cb(entry);
      } catch (err) {
        Logger.warn(TAG, '回调异常');
      }
    });
  }

  /**
   * 订阅安全事件（由 SecurityLogWindow 调用）
   */
  subscribe(callback: SecurityEventCallback): void {
    this.listeners.add(callback);
  }

  /**
   * 取消订阅
   */
  unsubscribe(callback: SecurityEventCallback): void {
    this.listeners.delete(callback);
  }

  /**
   * 获取历史日志缓冲区（返回副本）
   */
  getHistory(): SecurityLogEntry[] {
    const copy: SecurityLogEntry[] = [];
    for (let i: number = 0; i < this.logBuffer.length; i++) {
      copy.push(this.logBuffer[i]);
    }
    return copy;
  }

  /**
   * 获取缓冲区大小
   */
  getBufferSize(): number {
    return this.logBuffer.length;
  }

  /**
   * 获取订阅者数量
   */
  getSubscriberCount(): number {
    return this.listeners.size;
  }

  /**
   * 启用/禁用总线
   */
  setEnabled(enabled: boolean): void {
    this.enabled = enabled;
  }

  /**
   * 是否已启用
   */
  isEnabled(): boolean {
    return this.enabled;
  }

  /**
   * 清空缓冲区
   */
  clearBuffer(): void {
    this.logBuffer = [];
  }

  /**
   * 销毁实例（测试清理用）
   */
  static destroy(): void {
    if (SecurityEventBus.instance) {
      SecurityEventBus.instance.listeners.clear();
      SecurityEventBus.instance.logBuffer = [];
    }
    SecurityEventBus.instance = null;
  }
}
