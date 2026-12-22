// ============================================================
// common/network/WebSocketService.ets
// WSS 长连接管理（单例模式 + 断线重连 + 心跳保活）
//

//
// 核心职责:
//   1. 建立并维护与网关的 WSS (WebSocket Secure) 长连接
//   2. 接收网关实时推送的设备状态变更与上下线通知
//   3. 自动断线重连（1-5 次指数退避，之后 30s 慢速轮询，永不放弃）
//   4. 心跳保活（30s 间隔 ping）
//   5. 通过 WSSEventHandler 分发事件到 EventHub
//
// WSS 连接流程:
//   1. 连接建立 → 重置重连计数 → 启动心跳 → 更新 connectionStatus
//   2. 收到消息 → JSON 解析 → WSSEventHandler.dispatch()
//   3. 连接关闭 → 停止心跳 → 触发重连逻辑
//   4. 断开后自动重连：1-5 次指数退避，之后 30s 慢速轮询直至恢复
// ============================================================

import webSocket from '@ohos.net.webSocket';
import { BusinessError } from '@ohos.base';
import { WSSEvent } from './NetworkTypes';
import { WSSEventHandler } from './WSSEventHandler';
import { Logger } from '../utils/Logger';
import { EventHub, GlobalEvents } from '../utils/EventHub';

const TAG = 'WSS';

export class WebSocketService {
  private static instance: WebSocketService;

  /** 原生 WebSocket 实例 */
  private ws: webSocket.WebSocket | null = null;

  /** WSS 连接地址，如 "wss://192.168.1.100:3443/api/v1/ws" */
  private wssUrl: string = '';

  /** CA 证书文件路径（用于 WSS TLS 服务端证书校验） */
  private caPath: string = '';

  /**
   * 正在被主动关闭的旧 WebSocket 实例。
   *
   * ws.close() 触发的 close 事件可能是异步的（在事件循环的后续 tick 中触发）。
   * 在此期间 connect() 已将 this.ws 替换为新 ws，导致 close 回调的守卫
   * `this.ws !== ws` 失效（newWs !== oldWs，守卫通过）。
   * 该标志用于在 close 回调中精确识别"这是 disconnect() 主动关闭的连接"，
   * 防止异步 close 事件创建僵尸重连定时器。
   *
   * HTTPS/WSS 下 TLS 握手增加的事件循环 tick 数使该场景更易触发。
   */
  private closingWs: webSocket.WebSocket | null = null;

  // ---- 断线重连配置 ----

  /** 重连定时器 ID */
  private reconnectTimer: number | null = null;

  /** 快速重连次数上限（超出后进入慢速无限重连） */
  private readonly fastRetryLimit: number = 5;

  /** 当前已重连次数 */
  private reconnectAttempts: number = 0;

  /** 快速重连基础间隔（毫秒） */
  private readonly fastRetryBase: number = 3000;

  /** 慢速重连固定间隔（毫秒），超出 fastRetryLimit 后使用 */
  private readonly slowRetryInterval: number = 30000;

  // ---- 心跳配置 ----

  /** 心跳定时器 ID */
  private heartbeatTimer: number | null = null;

  /** 心跳间隔（毫秒） */
  private readonly heartbeatInterval: number = 30000;

  /** WSS 事件分发器 */
  private eventHandler: WSSEventHandler;

  private constructor() {
    this.eventHandler = new WSSEventHandler();
  }

  // ============================================================
  // 单例
  // ============================================================

  static getInstance(): WebSocketService {
    if (!WebSocketService.instance) {
      WebSocketService.instance = new WebSocketService();
    }
    return WebSocketService.instance;
  }

  // ============================================================
  // 初始化 / 连接
  // ============================================================

  /**
   * 初始化并建立 WSS 连接
   *
   * 由 EntryAbility.onCreate() 在网关发现/配置完成后调用。
   *
   * @param wssUrl 网关 WSS 端点，如 "wss://192.168.1.100:3443/api/v1/ws"
   * @param caPath 可选，CA 证书文件路径（用于 WSS TLS 服务端证书校验）
   */
  init(wssUrl: string, caPath?: string): void {
    this.wssUrl = wssUrl;
    this.caPath = caPath || '';
    Logger.info(TAG, '初始化');
    this.connect();
  }

  /**
   * 建立 WSS 连接
   *
   * 完整生命周期:
   *   创建 WebSocket → 注册回调 → 发起连接 → open/message/close/error
   */
  private connect(): void {
    // 先清理所有旧状态（timer、旧 ws），避免旧连接 close 事件干扰新连接
    this.disconnect();

    if (!this.wssUrl.startsWith('wss://') || !this.caPath) {
      Logger.error(TAG, '网关连接需要 WSS 和 CA 证书');
      return;
    }
    // 创建新的 WebSocket 实例
    const ws: webSocket.WebSocket = webSocket.createWebSocket();
    this.ws = ws;

    // ---- 注册事件回调 ----

    // 连接成功
    ws.on('open', (err: BusinessError) => {
      if (err) {
        Logger.error(TAG, '连接失败');
        return;
      }

      Logger.info(TAG, '已连接到网关');
      this.reconnectAttempts = 0;      // 重置重连计数
      // 不在此处清除 closingWs——旧连接的异步 close 可能晚于 open 触发
      // closingWs 由 close 回调匹配后自行清除

      // 清理上一个连接 close 回调可能创建的僵尸重连定时器。
      // connect() 开头的 disconnect() 调用 ws.close() 会触发 close 事件，
      // close 事件可能是异步的（HTTPS/WSS 下 TLS 握手增加事件循环 tick 数），
      // 若 close 回调在异步 tick 中触发，closingWs 守卫可能已被清除。
      // 此时连接已成功建立，必须销毁该僵尸定时器，否则它将到期拆除当前健康连接。
      if (this.reconnectTimer !== null) {
        clearTimeout(this.reconnectTimer);
        this.reconnectTimer = null;
      }

      this.startHeartbeat();           // 启动心跳

      // 更新全局连接状态（供 View 层的 ConnectionIndicator 绑定）
      try {
        AppStorage.set('connectionStatus', true);
      } catch (e) {
        // AppStorage 可能在非 UI 线程不可用，静默降级
      }

      // 通知 DeviceViewModel 等订阅者：WSS 已连接，可停用 HTTP 轮询
      try {
        EventHub.getInstance().emit(GlobalEvents.CONNECTION, { connected: true } as ESObject);
      } catch (e) {
        // 静默降级
      }
    });

    // 收到消息
    ws.on('message', (err: BusinessError, value: string | ArrayBuffer) => {
      if (err) {
        Logger.error(TAG, '消息错误');
        return;
      }
      try {
        const msg: WSSEvent = JSON.parse(value as string) as WSSEvent;
        this.eventHandler.dispatch(msg);
      } catch (e) {
        Logger.warn(TAG, 'JSON 解析失败');
      }
    });

    // 连接关闭
    ws.on('close', (err: BusinessError) => {
      // 若此连接正在被主动关闭（disconnect()），跳过重连逻辑。
      // closingWs 检查必须在 this.ws 检查之前：disconnect() 已将 this.ws 置 null，
      // 但 close 事件可能是异步的（HTTPS/WSS 下 TLS 握手增加事件循环 tick 数），
      // 当 close 回调触发时 this.ws 已被新 ws 替换，仅靠 this.ws !== ws 无法识别。
      if (this.closingWs === ws) {
        this.closingWs = null;
        return;
      }

      // 仅当触发事件的 ws 仍是当前活跃实例时才处理
      if (this.ws !== ws) {
        return;
      }

      Logger.warn(TAG, `连接关闭: ${err?.code || 'unknown'}`);

      this.stopHeartbeat();

      try {
        AppStorage.set('connectionStatus', false);
      } catch (e) {
        // 静默降级
      }

      // 通知 DeviceViewModel：WSS 已断开，启用 HTTP 降级
      try {
        EventHub.getInstance().emit(GlobalEvents.CONNECTION, { connected: false } as ESObject);
      } catch (e) {
        // 静默降级
      }

      this.scheduleReconnect();
    });

    // 连接错误
    ws.on('error', (err: BusinessError) => {
      Logger.error(TAG, `错误: ${err?.code || 'connection failed'}`);
    });

    // ---- 发起连接 ----
    const options: webSocket.WebSocketRequestOptions = { caPath: this.caPath };
    Logger.info(TAG, 'WSS 连接将使用 CA 证书');
    ws.connect(this.wssUrl, options, (err: BusinessError) => {
      if (err) {
        if (this.ws !== ws) {
          Logger.warn(TAG, 'connect 回调: 连接已被替换，忽略错误');
          return;
        }
        Logger.error(TAG, `connect 失败: ${err?.code || 'unknown error'}`);
        this.scheduleReconnect();
      }
    });
  }

  // ============================================================
  // 断线重连
  // ============================================================

  /**
   * 调度重连
   *
   * 两级策略:
   *   1-5 次: 指数退避快速重连 (3s, 4.5s, 6.75s, 10.125s, 15.2s)
   *   6 次起: 固定 30s 慢速轮询，无限重连直至成功
   *
   * 永不放弃重连，确保服务器重启 / WiFi 恢复 / 后台唤醒后最终都能恢复连接。
   */
  private scheduleReconnect(): void {
    // 防止重复调度
    if (this.reconnectTimer !== null) {
      return;
    }

    this.reconnectAttempts++;
    const isFast: boolean = this.reconnectAttempts <= this.fastRetryLimit;
    const delay: number = isFast
      ? Math.min(this.fastRetryBase * Math.pow(1.5, this.reconnectAttempts - 1), this.slowRetryInterval)
      : this.slowRetryInterval;

    Logger.info(TAG,
      `${(delay / 1000).toFixed(1)}s 后进行第 ${this.reconnectAttempts} 次重连` +
      (isFast ? ' (快速)' : ' (慢速轮询)'));

    this.reconnectTimer = setTimeout(() => {
      this.reconnectTimer = null;
      this.connect();
    }, delay);
  }

  // ============================================================
  // 心跳保活
  // ============================================================

  /**
   * 启动心跳定时器
   *
   * 每 heartbeatInterval 毫秒发送 ping 帧，
   * 保持 WSS 长连接活跃，防止被网关/中间代理断开。
   */
  private startHeartbeat(): void {
    this.stopHeartbeat();

    this.heartbeatTimer = setInterval(() => {
      if (this.ws) {
        this.ws.send('ping', (err: BusinessError) => {
          if (err) {
            Logger.warn(TAG, '心跳发送失败');
          }
        });
      }
    }, this.heartbeatInterval);
  }

  /**
   * 停止心跳定时器
   */
  private stopHeartbeat(): void {
    if (this.heartbeatTimer !== null) {
      clearInterval(this.heartbeatTimer);
      this.heartbeatTimer = null;
    }
  }

  /**
   * 前台恢复时强制重连
   *
   * 与 init() 的区别：init 首次连接时尚未建立过连接，
   * reconnect 在已有 URL 基础上重新建立连接（重置重连计数）。
   * 适用于 onForeground 场景：后台冻结导致连接断开后恢复。
   */
  reconnect(wssUrl?: string, caPath?: string): void {
    if (wssUrl) {
      this.wssUrl = wssUrl;
    }
    if (caPath) {
      this.caPath = caPath;
    }
    if (!this.wssUrl) {
      Logger.warn(TAG, 'reconnect: 尚未设置 wssUrl，跳过');
      return;
    }
    Logger.info(TAG, '前台恢复重连');
    this.reconnectAttempts = 0;  // 重置计数，给前台恢复一个干净的起点
    this.connect();
  }

  /**
   * 主动关闭连接
   *
   * 停止心跳、清除重连定时器、关闭 WebSocket。
   * 通常在应用退出或手动断开网关时调用。
   */
  disconnect(): void {
    Logger.info(TAG, '主动断开连接');

    this.stopHeartbeat();

    if (this.reconnectTimer !== null) {
      clearTimeout(this.reconnectTimer);
      this.reconnectTimer = null;
    }

    if (this.ws) {
      const oldWs = this.ws;
      this.ws = null;        // 先置空，使 close 回调守卫 this.ws !== ws 能识别为主动关闭
      this.closingWs = oldWs; // 额外标记：防止异步 close 事件通过守卫
      try {
        oldWs.close();
      } catch (e) {
        // 忽略关闭异常
      }
      // 不在此处清除 closingWs——close 事件可能是异步的
    }

    try {
      AppStorage.set('connectionStatus', false);
    } catch (e) {
      // 静默降级
    }
  }

  /**
   * 获取连接状态
   *
   * 仅当 WSS 连接已建立（open 回调已触发）且没有待重连定时器时返回 true。
   * ws 实例存在不代表连接已打开——connect() 调用后、TLS 握手期间仍为连接中。
   */
  isConnected(): boolean {
    return this.ws !== null && this.reconnectTimer === null;
  }
}
