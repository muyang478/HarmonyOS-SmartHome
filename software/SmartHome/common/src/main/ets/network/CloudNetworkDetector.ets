// ============================================================
// common/network/CloudNetworkDetector.ets
// 云端网络检测器 — LAN/Cloud 双模状态机
//

//
// 状态机（含滞后机制）:
//   LAN_PREFERRED --(LAN FAIL 2×)--> PROBING_CLOUD --(Cloud OK)--> CLOUD_ACTIVE
//                  <--(LAN OK 2×)--                  <--(Cloud FAIL)--> OFFLINE
//   OFFLINE → 任一恢复立即切换（无滞后）
//
// 输出:
//   - AppStorage.networkMode (string)
//   - EventHub CloudEvents.NETWORK_MODE_CHANGED
// ============================================================

import { Logger } from '../utils/Logger';
import { EventHub, CloudEvents, CloudNetworkModeChangedData } from '../utils/EventHub';
import { NetworkService } from './NetworkService';
import { ApiEndpoints } from './ApiEndpoints';
import { CloudApiService } from './CloudApiService';
import { NetworkMode } from './NetworkTypes';

const TAG = 'CloudNetworkDetector';

export class CloudNetworkDetector {
  private static instance: CloudNetworkDetector;

  private currentMode: NetworkMode = NetworkMode.LAN_PREFERRED;
  private lanFailCount: number = 0;
  private lanSuccessCount: number = 0;
  private checkTimer: number | null = null;
  private monitoring: boolean = false;
  private checkInProgress: boolean = false;

  private readonly CHECK_INTERVAL_MS: number = 5000;
  private readonly HYSTERESIS_THRESHOLD: number = 2;

  private constructor() {}

  static getInstance(): CloudNetworkDetector {
    if (!CloudNetworkDetector.instance) {
      CloudNetworkDetector.instance = new CloudNetworkDetector();
    }
    return CloudNetworkDetector.instance;
  }

  // ============================================================
  // 公共接口
  // ============================================================

  /**
   * 启动周期性健康检查。幂等 — 已在监控时跳过。
   * EntryAbility.initServices() 完成网关配置后调用。
   * 立即执行首次检查，之后每 CHECK_INTERVAL_MS 执行一次。
   */
  startMonitoring(): void {
    if (this.monitoring) {
      return;
    }
    this.monitoring = true;
    Logger.info(TAG, `启动网络模式监控 (间隔 ${this.CHECK_INTERVAL_MS}ms)`);

    // 初始写入默认值
    try {
      AppStorage.set('networkMode', this.currentMode);
    } catch (_e) {
      // AppStorage 可能未就绪
    }

    // 立即执行首次检查
    this.runHealthCheck();

    this.checkTimer = setInterval(() => {
      this.runHealthCheck();
    }, this.CHECK_INTERVAL_MS);
  }

  /**
   * 停止周期性健康检查。应用退出时调用。
   */
  stopMonitoring(): void {
    this.monitoring = false;
    if (this.checkTimer !== null) {
      clearInterval(this.checkTimer);
      this.checkTimer = null;
      Logger.info(TAG, '网络模式监控已停止');
    }
  }

  getCurrentMode(): NetworkMode {
    return this.currentMode;
  }

  isCloudActive(): boolean {
    return this.currentMode === NetworkMode.CLOUD_ACTIVE;
  }

  isLANPreferred(): boolean {
    return this.currentMode === NetworkMode.LAN_PREFERRED;
  }

  // ============================================================
  // 健康检查
  // ============================================================

  /**
   * 执行一次完整的健康检查并驱动状态机。
   */
  private async runHealthCheck(): Promise<void> {
    if (this.checkInProgress) {
      return;
    }
    this.checkInProgress = true;
    try {
      const results: boolean[] = await Promise.all([
        this.checkLANHealth(),
        this.checkCloudHealth(),
      ]);
      const lanOk: boolean = results[0];
      const cloudOk: boolean = results[1];

      Logger.debug(TAG, `健康检查: LAN=${lanOk} Cloud=${cloudOk} 当前=${this.currentMode}`);

      switch (this.currentMode) {
        case NetworkMode.LAN_PREFERRED:
          if (lanOk) {
            this.lanFailCount = 0;
          } else {
            this.lanFailCount++;
            Logger.info(TAG, `LAN 不可达 (${this.lanFailCount}/${this.HYSTERESIS_THRESHOLD})`);
            if (this.lanFailCount >= this.HYSTERESIS_THRESHOLD) {
              this.transitionTo(NetworkMode.PROBING_CLOUD);
            }
          }
          break;

        case NetworkMode.PROBING_CLOUD:
          if (cloudOk) {
            this.transitionTo(NetworkMode.CLOUD_ACTIVE);
          } else {
            this.transitionTo(NetworkMode.OFFLINE);
          }
          break;

        case NetworkMode.CLOUD_ACTIVE:
          if (lanOk) {
            this.lanSuccessCount++;
            Logger.info(TAG, `LAN 恢复 (${this.lanSuccessCount}/${this.HYSTERESIS_THRESHOLD})`);
            if (this.lanSuccessCount >= this.HYSTERESIS_THRESHOLD) {
              this.transitionTo(NetworkMode.LAN_PREFERRED);
            }
          } else {
            this.lanSuccessCount = 0;
            // 云端也检查一下
            if (!cloudOk) {
              this.transitionTo(NetworkMode.OFFLINE);
            }
          }
          break;

        case NetworkMode.OFFLINE:
          // 从 OFFLINE 恢复无滞后，立刻切换
          if (lanOk) {
            this.transitionTo(NetworkMode.LAN_PREFERRED);
          } else if (cloudOk) {
            this.transitionTo(NetworkMode.CLOUD_ACTIVE);
          }
          break;
      }
    } finally {
      this.checkInProgress = false;
    }
  }

  /**
   * 检查 LAN 网关健康状态。
   * 通过 NetworkService 请求 /api/v1/health。
   */
  private async checkLANHealth(): Promise<boolean> {
    try {
      const baseUrl = AppStorage.get<string>('gatewayBaseUrl');
      if (!baseUrl) {
        return false;
      }
      await NetworkService.getInstance().get(ApiEndpoints.HEALTH);
      return true;
    } catch (e) {
      return false;
    }
  }

  /**
   * 检查云端健康状态。
   * 通过 CloudApiService.fetchToken() 验证。
   */
  private async checkCloudHealth(): Promise<boolean> {
    try {
      await CloudApiService.getInstance().fetchToken();
      return true;
    } catch (e) {
      return false;
    }
  }

  // ============================================================
  // 状态转换
  // ============================================================

  /**
   * 切换到新模式并通知系统。
   * - 写入 AppStorage.networkMode
   * - 发送 CloudEvents.NETWORK_MODE_CHANGED 事件
   * - 重置相关计数器
   */
  private transitionTo(newMode: NetworkMode): void {
    if (newMode === this.currentMode) {
      return;
    }

    const previousMode = this.currentMode;
    this.currentMode = newMode;
    Logger.info(TAG, `网络模式切换: ${previousMode} → ${newMode}`);

    // 重置计数器
    this.lanFailCount = 0;
    this.lanSuccessCount = 0;

    // 写入 AppStorage（供 UI 层 @StorageLink 绑定）
    try {
      AppStorage.set('networkMode', newMode);
    } catch (_e) {
      // 静默降级
    }

    // 更新网关连接状态：CLOUD_ACTIVE 视为已连接，其他模式重置为 false。
    // LAN_PREFERRED 的重置由 WSS open/close 回调后续补回 true。
    try {
      AppStorage.set('connectionStatus', newMode === NetworkMode.CLOUD_ACTIVE);
    } catch (_e) {
      // 静默降级
    }

    // 通知订阅者
    const payload: CloudNetworkModeChangedData = {
      mode: newMode,
      previousMode: previousMode,
    };
    EventHub.getInstance().emit(CloudEvents.NETWORK_MODE_CHANGED, payload as ESObject);
  }
}
