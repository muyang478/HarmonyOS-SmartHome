// ============================================================
// common/network/GatewayDiscoverer.ets
// 局域网网关自动发现（UDP 广播监听）
//

//
// 核心职责:
//   1. 监听网关发出的 UDP 广播包（端口 9527）
//   2. 解析广播包中的网关 IP/端口/版本信息
//   3. 发现成功后通过 EventHub 通知 AppStorage/ViewModel
//   4. 10 秒超时后提示用户手动配置
//
// 网关广播协议:
//   UDP 广播至 255.255.255.255:9527，间隔 5 秒
//   消息格式: { "service": "smarthome-gateway", "host": "...", "port": 3000, "httpsPort": 3443, "version": "1.0.0", "timestamp": 1701234567890 }
// ============================================================

import socket from '@ohos.net.socket';
import { BusinessError } from '@ohos.base';
import util from '@ohos.util';
import { Logger } from '../utils/Logger';
import { EventHub } from '../utils/EventHub';
import { GatewayEvents, GatewayDiscoveredData } from '../utils/EventHub';

const TAG = 'GatewayDiscoverer';

/** 网关 UDP 广播端口 */
const DISCOVERY_PORT: number = 9527;

/** 发现超时时间（毫秒） */
const DISCOVERY_TIMEOUT: number = 10000;

/** 网关广播消息中的服务标识 */
const GATEWAY_SERVICE_NAME: string = 'smarthome-gateway';

/**
 * 网关发现信息
 */
export interface GatewayInfo {
  /** 网关局域网 IP */
  host: string;
  /** HTTP 服务端口 */
  port: number;
  /** HTTPS 服务端口（0 表示未启用 HTTPS） */
  httpsPort: number;
  /** 网关服务版本号 */
  version: string;
}

/**
 * 局域网网关自动发现器
 *
 * 单例模式，通过 UDP 端口 9527 监听网关的周期性广播。
 *
 * 使用方式:
 *   const discoverer = GatewayDiscoverer.getInstance();
 *   discoverer.startDiscovery();
 */
export class GatewayDiscoverer {
  private static instance: GatewayDiscoverer;

  private udpSocket: socket.UDPSocket | null = null;
  private discoveryTimer: number | null = null;
  private isDiscovering: boolean = false;

  private constructor() {
    // 私有构造函数，确保单例
  }

  /**
   * 获取单例
   */
  static getInstance(): GatewayDiscoverer {
    if (!GatewayDiscoverer.instance) {
      GatewayDiscoverer.instance = new GatewayDiscoverer();
    }
    return GatewayDiscoverer.instance;
  }

  // ============================================================
  // 公开方法
  // ============================================================

  /**
   * 启动 UDP 广播监听，发现局域网网关
   *
   * 成功发现网关后:
   *   1. 自动调用 stopDiscovery() 停止监听
   *   2. 通过 EventHub 发送 GatewayEvents.DISCOVERED 事件
   *   3. 调用 onDiscovered 回调（若提供）
   *
   * 超时（10 秒）后:
   *   1. 自动停止监听
   *   2. 通过 EventHub 发送 GatewayEvents.NOT_FOUND 事件
   *   3. 调用 onTimeout 回调（若提供）
   *
   * @param onDiscovered 可选，发现网关后的自定义回调
   * @param onTimeout    可选，超时后的自定义回调
   */
  async startDiscovery(
    onDiscovered?: (gw: GatewayInfo) => void,
    onTimeout?: () => void
  ): Promise<void> {
    if (this.isDiscovering) {
      Logger.warn(TAG, '已在发现中，跳过重复启动');
      return;
    }

    this.isDiscovering = true;

    try {
      this.udpSocket = socket.constructUDPSocketInstance();

      const bindAddr: socket.NetAddress = {
        address: '0.0.0.0',
        port: DISCOVERY_PORT,
        family: 1,
      };
      await this.udpSocket.bind(bindAddr);

      // 注册消息回调
      this.udpSocket.on('message', (info: socket.SocketMessageInfo) => {
        this.handleMessage(info.message, onDiscovered);
      });

      Logger.info(TAG, `UDP 广播监听已启动 (端口 ${DISCOVERY_PORT})`);

      // 超时定时器
      if (onTimeout) {
        this.discoveryTimer = setTimeout(() => {
          Logger.warn(TAG, `发现超时 (${DISCOVERY_TIMEOUT / 1000}s)`);
          this.stopDiscovery();
          EventHub.getInstance().emit(GatewayEvents.NOT_FOUND, {});
          onTimeout();
        }, DISCOVERY_TIMEOUT);
      }

    } catch (err) {
      const error = err as BusinessError;
      Logger.error(TAG, 'UDP 监听启动失败');
      this.isDiscovering = false;
      if (onTimeout) {
        onTimeout();
      }
    }
  }

  /**
   * 停止 UDP 监听并清理资源
   *
   * 关闭 UDP socket、清除超时定时器。
   * 多次调用安全（幂等）。
   */
  stopDiscovery(): void {
    if (this.discoveryTimer !== null) {
      clearTimeout(this.discoveryTimer);
      this.discoveryTimer = null;
    }

    if (this.udpSocket) {
      try {
        this.udpSocket.close();
        Logger.info(TAG, 'UDP 监听已停止');
      } catch (e) {
        Logger.warn(TAG, 'UDP socket 关闭异常');
      }
      this.udpSocket = null;
    }

    this.isDiscovering = false;
  }

  /**
   * 是否正在发现中
   */
  isActive(): boolean {
    return this.isDiscovering;
  }

  // ============================================================
  // 私有方法
  // ============================================================

  /**
   * 处理收到的 UDP 消息
   *
   * 解析 JSON → 校验 service 字段 → 提取网关信息 → 通知 EventHub
   *
   * @param rawData     UDP 原始数据（ArrayBuffer）
   * @param onDiscovered 发现回调（可为空）
   */
  handleMessage(rawData: ArrayBuffer, onDiscovered?: (gw: GatewayInfo) => void): void {
    try {
      const decoder: util.TextDecoder = util.TextDecoder.create('utf-8');
      const jsonStr: string = decoder.decodeWithStream(new Uint8Array(rawData), { stream: false });

      const gw: GatewayInfo | null = this.parseGatewayMessage(jsonStr);
      if (gw === null) {
        return;
      }

      Logger.info(TAG, '发现网关');

      // 停止继续监听
      this.stopDiscovery();

      // 通知 EventHub
      const useHttps: boolean = gw.httpsPort > 0;
      const protocol: string = useHttps ? 'https' : 'http';
      const port: number = useHttps ? gw.httpsPort : gw.port;
      const baseUrl: string = `${protocol}://${gw.host}:${port}`;
      const wssUrl: string = `${useHttps ? 'wss' : 'ws'}://${gw.host}:${port}/api/v1/ws`;

      const eventData: GatewayDiscoveredData = {
        host: gw.host,
        baseUrl: baseUrl,
        wssUrl: wssUrl,
      };
      EventHub.getInstance().emit(GatewayEvents.DISCOVERED, eventData);

      // 调用自定义回调
      if (onDiscovered) {
        onDiscovered(gw);
      }

    } catch (err) {
      Logger.warn(TAG, 'UDP 数据解析失败');
    }
  }

  /**
   * 解析网关广播消息
   *
   * 提取为公共方法以便测试。
   *
   * @param jsonStr 接收到的 JSON 字符串
   * @returns GatewayInfo 或 null（若 service 不匹配或解析失败）
   */
  parseGatewayMessage(jsonStr: string): GatewayInfo | null {
    try {
      const msg: Record<string, ESObject> = JSON.parse(jsonStr) as Record<string, ESObject>;

      // 校验服务标识
      const service: string = msg['service'] as string;
      if (!service || service !== GATEWAY_SERVICE_NAME) {
        return null;
      }

      const host: string = msg['host'] as string;
      if (!host || typeof host !== 'string') {
        Logger.warn(TAG, '广播消息缺少有效 host 字段');
        return null;
      }

      const port: number = (msg['port'] as number) || 3000;
      // 仅在网管显式广播 httpsPort 且值不同于 port 时使用 HTTPS
      const rawHttps: ESObject = msg['httpsPort'];
      const httpsPort: number = (typeof rawHttps === 'number' && rawHttps as number > 0)
        ? rawHttps as number : 0;
      const version: string = (msg['version'] as string) || '1.0.0';

      const gw: GatewayInfo = {
        host: host,
        port: port,
        httpsPort: httpsPort,
        version: version,
      };

      return gw;

    } catch (err) {
      Logger.warn(TAG, 'JSON 解析失败');
      return null;
    }
  }
}
