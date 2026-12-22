import { AbilityConstant, ConfigurationConstant, UIAbility, Want, wantAgent, WantAgent } from '@kit.AbilityKit';
import { backgroundTaskManager } from '@kit.BackgroundTasksKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import { util } from '@kit.ArkTS';
import {
  UserPreferenceStore,
  GatewayDiscoverer,
  GatewayInfo,
  NetworkService,
  WebSocketService,
  Logger,
  ThingModelRegistry,
  DeviceRepository,
  SecurityProvider,
  CloudNetworkDetector,
} from 'common';
import { DeviceViewModel } from '../viewmodel/DeviceViewModel';

const DOMAIN = 0x0000;
const TAG = 'EntryAbility';

export default class EntryAbility extends UIAbility {
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    try {
      this.context.getApplicationContext().setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET);
    } catch (err) {
      hilog.error(DOMAIN, 'testTag', 'Failed to set colorMode. Cause: %{private}s', JSON.stringify(err));
    }
    hilog.info(DOMAIN, 'testTag', '%{private}s', 'Ability onCreate');

    this.initServices();
  }

  onDestroy(): void {
    hilog.info(DOMAIN, 'testTag', '%{private}s', 'Ability onDestroy');
    this.stopBackgroundKeepAlive();
    CloudNetworkDetector.getInstance().stopMonitoring();
    WebSocketService.getInstance().disconnect();
    GatewayDiscoverer.getInstance().stopDiscovery();
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    hilog.info(DOMAIN, 'testTag', '%{private}s', 'Ability onWindowStageCreate');

    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        hilog.error(DOMAIN, 'testTag', 'Failed to load the content. Cause: %{private}s', JSON.stringify(err));
        return;
      }
      hilog.info(DOMAIN, 'testTag', 'Succeeded in loading the content.');
    });
  }

  onWindowStageDestroy(): void {
    hilog.info(DOMAIN, 'testTag', '%{private}s', 'Ability onWindowStageDestroy');
  }

  onForeground(): void {
    hilog.info(DOMAIN, 'testTag', '%{private}s', 'Ability onForeground');

    // 退回前台，释放后台长时任务资源
    this.stopBackgroundKeepAlive();

    // 回到前台时重建 WSS 长连接（后台时被系统冻结已断开）
    const wssUrl = AppStorage.get<string>('gatewayWSSUrl');
    if (wssUrl && wssUrl.startsWith('wss://') && this.caPath) {
      Logger.info(TAG, '前台恢复，重新建立 WSS 连接');
      WebSocketService.getInstance().reconnect(wssUrl, this.caPath);

      // 刷新设备状态（WSS 连接期间的变更可能已丢失）
      DeviceViewModel.getInstance().refreshAllDevices();
    }

    // 前台恢复时立即触发一次网络模式检测
    CloudNetworkDetector.getInstance().startMonitoring();
  }

  onBackground(): void {
    hilog.info(DOMAIN, 'testTag', '%{private}s', 'Ability onBackground');

    // 用户锁屏/切后台 → 启动后台长时任务，延长 WSS 存活时间
    this.startBackgroundKeepAlive();
  }

  // ============================================================
  // 服务初始化编排
  // ============================================================

  private async initServices(): Promise<void> {
    // 0. 加载 CA 根证书（最先执行，确保后续 HTTPS/WSS 通信可用）
    try {
      const caResult = await SecurityProvider.getInstance().loadCACertificate(this.context);
      if (caResult.success) {
        this.caPath = await SecurityProvider.getInstance().ensureCaFile(this.context);
        Logger.info(TAG, 'CA 证书已就绪');
      } else {
        Logger.warn(TAG, 'CA 证书加载失败');
      }
    } catch (err) {
      Logger.warn(TAG, 'CA 证书初始化异常');
    }

    // 1. 初始化持久化存储
    try {
      await UserPreferenceStore.getInstance().init(this.context);
      Logger.info(TAG, 'UserPreferenceStore 已初始化');
    } catch (err) {
      Logger.error(TAG, 'UserPreferenceStore 初始化失败');
      return;
    }

    // 2. 加载物模型 TSL 定义（必须在 DeviceViewModel 订阅事件前完成注册）
    await this.loadThingModels();

    // 3. 初始化 DeviceViewModel（订阅 EventHub，必须在连接前完成）
    DeviceViewModel.getInstance().init();

    // 4. 加载本地设备缓存（启动时即展示已配网设备，无需等待 WSS/HTTP）
    await DeviceRepository.getInstance().load();
    DeviceViewModel.getInstance().loadFromLocalCache();

    // 5. 从 Preferences 同步网关配置到 AppStorage，确保 Index 页面在 initServices
    //    完成前即可立即获取到持久化的配置值，避免 Index 渲染时显示"网关未配置"。
    const prefs = UserPreferenceStore.getInstance();
    const gatewayConfigured = await prefs.getBoolean('gatewayConfigured', false);

    if (gatewayConfigured) {
      const baseUrl = await prefs.getString('gatewayBaseUrl', '');
      const wssUrl = await prefs.getString('gatewayWSSUrl', '');
      const host = await prefs.getString('gatewayHost', '');

      if (baseUrl.startsWith('https://') && wssUrl.startsWith('wss://') && this.caPath) {
        // 先将持久化值写入 AppStorage，确保 GatewayCard 立即可用
        AppStorage.set('gatewayConfigured', true);
        AppStorage.set('gatewayHost', host);
        AppStorage.set('gatewayBaseUrl', baseUrl);
        AppStorage.set('gatewayWSSUrl', wssUrl);
        AppStorage.set('gatewayDiscoveryStatus', 'connecting');
        // connectionStatus 在 WSS open 回调中设置，先保持 false

        Logger.info(TAG, '使用已保存的网关配置');
        this.connectToGateway(baseUrl, wssUrl, host, this.caPath);
      } else {
        Logger.warn(TAG, 'gatewayConfigured=true 但缺少 URL，启动发现');
        this.startDiscovery();
      }
    } else {
      Logger.info(TAG, '无已保存的网关配置，启动 UDP 自动发现');
      this.startDiscovery();
    }

    // 6. 启动云端网络模式检测（独立于 LAN，云端可能是唯一通道）
    try {
      CloudNetworkDetector.getInstance().startMonitoring();
      Logger.info(TAG, 'CloudNetworkDetector 监控已启动');
    } catch (err) {
      Logger.warn(TAG, 'CloudNetworkDetector 启动失败');
    }
  }

  /**
   * 从 rawfile/tsl/ 加载所有物模型 TSL JSON 文件
   *
   * 遍历硬编码的文件名列表，通过 resourceManager.getRawFileContent 读取，
   * 解码为字符串后调用 ThingModelRegistry.registerFromJson() 注册。
   */
  private async loadThingModels(): Promise<void> {
    const tslFiles: string[] = [
      'tsl/light.json',
      'tsl/door.json',
      'tsl/air_conditioner.json',
      'tsl/temp_humidity.json',
    ];

    const registry = ThingModelRegistry.getInstance();

    for (const path of tslFiles) {
      try {
        const rawData: Uint8Array = await this.context.resourceManager.getRawFileContent(path);
        const jsonStr: string = util.TextDecoder.create('utf-8', { ignoreBOM: true })
          .decodeToString(rawData);
        registry.registerFromJson(jsonStr);
        Logger.info(TAG, `物模型已加载: ${path}`);
      } catch (err) {
        Logger.warn(TAG, '物模型加载失败');
      }
    }

    Logger.info(TAG, `物模型注册完成: ${registry.getRegisteredCount()} 种设备类型`);
  }

  /**
   * caPath 在 initServices() 中加载 CA 证书后赋值，供 startDiscovery / connectToGateway 使用。
   * 仅当 CA 证书加载成功时为非空字符串；为空则 NetworkService / WebSocketService
   * 将拒绝连接网关。
   */
  private caPath: string = '';

  /** 后台任务 ID，用于息屏后保活（延长进程存活时间） */
  private bgTaskId: number = -1;

  /**
   * 启动后台长时任务，息屏后短暂保活进程（最长 3 分钟）。
   * 防止用户锁屏 → APP 立刻被系统冻结 → WSS 心跳丢失 → 网关判断连接断开。
   */
  private startBackgroundKeepAlive(): void {
    try {
      const agentInfo: wantAgent.WantAgentInfo = {
        wants: [
          {
            bundleName: 'com.example.smarthome',
            abilityName: 'EntryAbility',
          },
        ],
        operationType: wantAgent.OperationType.START_ABILITY,
        requestCode: 0,
        wantAgentFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG],
      };

      wantAgent.getWantAgent(agentInfo).then((agent: WantAgent) => {
        try {
          backgroundTaskManager.startBackgroundRunning(this.context,
            backgroundTaskManager.BackgroundMode.DATA_TRANSFER, agent).then(() => {
            this.bgTaskId = 1;
            Logger.info(TAG, '后台任务已启动，息屏后将短期保活 WSS 连接');
          });
        } catch (err) {
          Logger.warn(TAG, '启动后台任务失败');
        }
      });
    } catch (err) {
      Logger.warn(TAG, '创建 WantAgent 失败');
    }
  }

  private stopBackgroundKeepAlive(): void {
    if (this.bgTaskId !== -1) {
      try {
        backgroundTaskManager.stopBackgroundRunning(this.context);
        this.bgTaskId = -1;
        Logger.info(TAG, '后台任务已停止');
      } catch (err) {
        Logger.warn(TAG, '停止后台任务失败');
      }
    }
  }

  /**
   * 启动 UDP 局域网网关自动发现
   */
  private startDiscovery(): void {
    const discoverer = GatewayDiscoverer.getInstance();
    const caPath = this.caPath;

    discoverer.startDiscovery(
      (gw: GatewayInfo) => {
        // 发现成功
        if (!caPath || !(gw.httpsPort > 0)) return;
        const protocol: string = 'https';
        const port: number = gw.httpsPort;
        const baseUrl = `${protocol}://${gw.host}:${port}`;
        const wssProtocol = 'wss';
        const wssUrl = `${wssProtocol}://${gw.host}:${port}/api/v1/ws`;

        Logger.info(TAG, '自动发现网关');

        // 持久化保存
        UserPreferenceStore.getInstance().saveGatewayConfig(baseUrl, wssUrl, gw.host);

        this.connectToGateway(baseUrl, wssUrl, gw.host, caPath);
      },
      () => {
        // 发现超时
        Logger.warn(TAG, '网关自动发现超时，提示用户手动配置');
        try {
          AppStorage.set('gatewayDiscoveryStatus', 'not_found');
        } catch (e) {
          // 静默降级
        }
      }
    );
  }

  /**
   * 建立网关连接（HTTPS + WSS）
   *
   * @param caPath 可选，CA 证书文件路径。仅 HTTPS/WSS 模式使用；
   *               为空时 NetworkService / WebSocketService 回退到不校验证书模式。
   */
  private connectToGateway(baseUrl: string, wssUrl: string, host: string, caPath?: string): void {
    Logger.info(TAG, '正在连接网关');

    // 写入 AppStorage（供 UI 层绑定）
    try {
      AppStorage.set('gatewayBaseUrl', baseUrl);
      AppStorage.set('gatewayWSSUrl', wssUrl);
      AppStorage.set('gatewayHost', host);
      AppStorage.set('gatewayConfigured', true);
      AppStorage.set('gatewayDiscoveryStatus', 'connecting');
    } catch (e) {
      // 静默降级
    }

    // 初始化 HTTP 客户端（传入 CA 证书路径用于 TLS 服务端校验）
    NetworkService.getInstance().init(baseUrl, caPath);

    // 建立 WebSocket 长连接（传入 CA 证书路径用于 WSS TLS 校验）
    WebSocketService.getInstance().init(wssUrl, caPath);

    // HTTP 兜底拉取：不依赖 WSS INITIAL_SYNC（网关重启后为空），
    // WSS 连接建立后立即通过 HTTP 拉取全量设备列表
    DeviceViewModel.getInstance().refreshAllDevices();
  }
}
