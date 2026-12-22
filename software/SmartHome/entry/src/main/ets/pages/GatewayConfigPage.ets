// ============================================================
// entry/pages/GatewayConfigPage.ets
// 网关配置页面 — 独立的网关连接配置，支持只读/编辑双模式
//
// 核心功能:
//   1. 只读模式：展示当前网关配置详情，不可编辑
//   2. 编辑模式：可输入 IP/端口/协议，配置/取消按钮
//   3. "重新配置"按钮：从只读切换到编辑模式
//   4. 连接状态提示："正在连接网关…"/"连接成功！"
// ============================================================

import { router } from '@kit.ArkUI';
import {
  UserPreferenceStore,
  StorageKeys,
  NetworkService,
  WebSocketService,
  SecurityProvider,
  Logger,
  ApiEndpoints,
} from 'common';
import { DeviceViewModel } from '../viewmodel/DeviceViewModel';
import { ConnectionIndicator } from '../components/ConnectionIndicator';

const TAG = 'GatewayConfigPage';

@Entry
@Component
export struct GatewayConfigPage {
  /** 是否处于编辑模式 */
  @State isEditing: boolean = false;
  /** 之前是否已配置过网关 */
  @State wasConfigured: boolean = false;
  /** 保存的原始配置（取消时恢复） */
  private savedHost: string = '';
  private savedPort: string = '';
  private savedProtocol: string = '';

  /** 网关 IP 地址 */
  @State gatewayHost: string = '';
  /** 网关端口 */
  @State gatewayPort: string = '3443';
  /** 协议 (仅 HTTPS) */
  @State gatewayProtocol: string = 'https';
  /** 连接状态提示 */
  @State connectHint: string = '';
  @State connectSuccess: boolean = false;
  /** 是否正在连接中 */
  @State isConnecting: boolean = false;

  aboutToAppear(): void {
    this.loadConfig();
  }

  /**
   * 从持久化存储加载网关配置
   */
  private async loadConfig(): Promise<void> {
    const store = UserPreferenceStore.getInstance();
    const configured = await store.getBoolean(StorageKeys.GATEWAY_CONFIGURED, false);
    const host = await store.getString(StorageKeys.GATEWAY_HOST, '');
    const baseUrl = await store.getString(StorageKeys.GATEWAY_BASE_URL, '');

    this.wasConfigured = configured && host.length > 0 && baseUrl.startsWith('https://');

    if (this.wasConfigured) {
      this.gatewayHost = host;
      // 从 baseUrl 解析协议和端口
      const protoMatch = baseUrl.match(/^(https?):\/\//);
      if (protoMatch) {
        this.gatewayProtocol = protoMatch[1];
      }
      const portMatch = baseUrl.match(/:(\d+)$/);
      if (portMatch) {
        this.gatewayPort = portMatch[1];
      }
      // 保存原始配置用于取消恢复
      this.savedHost = this.gatewayHost;
      this.savedPort = this.gatewayPort;
      this.savedProtocol = this.gatewayProtocol;
      // 已配置 → 只读模式
      this.isEditing = false;
    } else {
      // 未配置 → 编辑模式
      this.isEditing = true;
    }
  }

  build() {
    Column() {
      // ---- 顶部导航栏 ----
      Row() {
        Button() {
          Text('←')
            .fontSize(20)
            .fontColor('#1A1A1A')
        }
        .backgroundColor(Color.Transparent)
        .width(40)
        .height(40)
        .borderRadius(20)
        .onClick(() => {
          router.back();
        })

        Text('网关配置')
          .fontSize(17)
          .fontWeight(FontWeight.Bold)
          .layoutWeight(1)
          .textAlign(TextAlign.Center)

        ConnectionIndicator({ showLabel: false })
      }
      .width('100%')
      .padding({ left: 8, right: 12, top: 18, bottom: 18 })

      Divider()
        .strokeWidth(0.5)
        .color('#E0E0E0')

      // ---- 内容区 ----
      Scroll() {
        Column() {

          // ========================================
          // 网关连接
          // ========================================
          this.SectionHeader('网关连接')

          Column() {
            // ---- 右上角：重新配置按钮 / 删除配置按钮 / 连接提示 ----
            Row() {
              Blank()

              if (!this.isEditing) {
                Text('删除配置')
                  .fontSize(13)
                  .fontColor('#FF4444')
                  .margin({ right: 16 })
                  .onClick(() => {
                    this.clearGatewayConfig();
                  })

                Text('重新配置')
                  .fontSize(13)
                  .fontColor('#4A90D9')
                  .onClick(() => {
                    // 清空输入框，切换为编辑模式
                    this.gatewayHost = '';
                    this.gatewayPort = '3443';
                    this.gatewayProtocol = 'https';
                    this.isEditing = true;
                  })
              } else if (this.connectHint) {
                Text(this.connectHint)
                  .fontSize(13)
                  .fontColor(this.connectSuccess ? '#4CAF50' : '#999999')
              }
            }
            .width('100%')
            .padding({ right: 16, top: 12 })

            // ---- 只读模式：展示当前配置详情 ----
            if (!this.isEditing) {
              Row() {
                Text('网关 IP')
                  .fontSize(14)
                  .fontColor('#333333')
                  .width(80)

                Text(this.gatewayHost || '-')
                  .fontSize(14)
                  .fontColor('#666666')
                  .layoutWeight(1)
              }
              .width('100%')
              .padding({ left: 16, right: 16, top: 12, bottom: 12 })

              Divider()
                .strokeWidth(0.5)
                .color('#F0F0F0')
                .margin({ left: 16 })

              Row() {
                Text('网关端口')
                  .fontSize(14)
                  .fontColor('#333333')
                  .width(80)

                Text(this.gatewayPort || '-')
                  .fontSize(14)
                  .fontColor('#666666')
                  .layoutWeight(1)
              }
              .width('100%')
              .padding({ left: 16, right: 16, top: 12, bottom: 12 })

              Divider()
                .strokeWidth(0.5)
                .color('#F0F0F0')
                .margin({ left: 16 })

              Row() {
                Text('协议')
                  .fontSize(14)
                  .fontColor('#333333')
                  .width(80)

                Text(this.gatewayProtocol.toUpperCase())
                  .fontSize(14)
                  .fontColor('#666666')
                  .layoutWeight(1)
              }
              .width('100%')
              .padding({ left: 16, right: 16, top: 12, bottom: 12 })
            } else {
              // ---- 编辑模式：可编辑的输入区域 ----
              this.InputRow('网关 IP', this.gatewayHost, '192.168.1.1',
                (value: string) => { this.gatewayHost = value; })

              Divider()
                .strokeWidth(0.5)
                .color('#F0F0F0')
                .margin({ left: 16 })

              this.InputRow('网关端口', this.gatewayPort, '3443',
                (value: string) => { this.gatewayPort = value; })

              Divider()
                .strokeWidth(0.5)
                .color('#F0F0F0')
                .margin({ left: 16 })

              // 协议选择
              Row() {
                Text('协议')
                  .fontSize(14)
                  .fontColor('#333333')
                  .width(80)

                Row() {
                  Text('HTTPS')
                    .fontSize(13)
                    .fontColor('#4A90D9')
                }
                .layoutWeight(1)
                .justifyContent(FlexAlign.Start)
              }
              .width('100%')
              .padding({ left: 16, right: 16, top: 12, bottom: 12 })
            }
          }
          .width('100%')
          .backgroundColor('#FFFFFF')
          .borderRadius(12)
          .shadow({
            radius: 4,
            color: '#00000010',
            offsetX: 0,
            offsetY: 2,
          })

          // ---- 编辑模式下的操作按钮 ----
          if (this.isEditing) {
            Row() {
              Button('配置网关')
                .fontSize(15)
                .backgroundColor(this.isConnecting ? '#B0C4DE' : '#4A90D9')
                .fontColor(Color.White)
                .borderRadius(8)
                .height(44)
                .layoutWeight(1)
                .enabled(!this.isConnecting)
                .onClick(() => {
                  this.connectGateway();
                })

              Button('取消')
                .fontSize(15)
                .backgroundColor(Color.Transparent)
                .fontColor('#4A90D9')
                .border({ width: 1, color: '#4A90D9' })
                .borderRadius(8)
                .height(44)
                .layoutWeight(1)
                .margin({ left: 12 })
                .onClick(() => {
                  this.handleCancel();
                })
            }
            .width('100%')
            .padding({ left: 16, right: 16, top: 16 })
          }

          // 底部留白
          Blank().height(24)
        }
        .width('100%')
        .padding({ left: 16, right: 16 })
      }
      .layoutWeight(1)
      .scrollBar(BarState.Off)
      .align(Alignment.TopStart)
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#F5F5F5')
    .justifyContent(FlexAlign.Start)
  }

  // ============================================================
  // UI Builders
  // ============================================================

  @Builder SectionHeader(title: string) {
    Text(title)
      .fontSize(13)
      .fontWeight(FontWeight.Medium)
      .fontColor('#999999')
      .padding({ left: 4, top: 12, bottom: 8 })
      .width('100%')
  }

  @Builder InputRow(label: string, value: string, placeholder: string, onChange: (v: string) => void) {
    Row() {
      Text(label)
        .fontSize(14)
        .fontColor('#333333')
        .width(80)

      TextInput({ text: value, placeholder: placeholder })
        .onChange(onChange)
        .layoutWeight(1)
        .fontSize(14)
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 12, bottom: 12 })
  }

  // ============================================================
  // 业务逻辑
  // ============================================================

  /**
   * 连接网关
   *
   * 先验证输入 → 通过健康检查验证连通性 → 验证成功才保存配置 → 发起 WSS 连接。
   * 若健康检查失败（协议/端口不匹配等），不持久化配置，不退出编辑模式。
   */
  private async connectGateway(): Promise<void> {
    if (!this.gatewayHost) {
      this.connectHint = '请输入网关 IP 地址';
      this.connectSuccess = false;
      return;
    }

    this.isConnecting = true;
    this.connectHint = '正在连接网关…';
    this.connectSuccess = false;

    const protocol = this.gatewayProtocol;
    const port = parseInt(this.gatewayPort) || 3443;
    const baseUrl = `${protocol}://${this.gatewayHost}:${port}`;
    const wsProtocol = 'wss';
    const wssUrl = `${wsProtocol}://${this.gatewayHost}:${port}/api/v1/ws`;

    try {
      // 1. 先用 HTTP/HTTPS 健康检查验证连通性（成功后才持久化配置）
      const caPath = SecurityProvider.getInstance().getCaPath();
      if (!caPath) {
        this.connectHint = '缺少网关 CA 证书，请重新构建应用';
        return;
      }
      NetworkService.getInstance().init(baseUrl, caPath);

      this.connectHint = '正在验证连接…';
      const response = await NetworkService.getInstance().get<Record<string, Object>>('/api/v1/health');

      if (response.code !== 200) {
        this.connectHint = '网关响应异常';
        this.connectSuccess = false;
        return;
      }

      // 2. 健康检查通过，持久化配置
      const store = UserPreferenceStore.getInstance();
      const result = await store.saveGatewayConfig(baseUrl, wssUrl, this.gatewayHost);

      if (!result.success) {
        this.connectHint = '配置保存失败';
        this.connectSuccess = false;
        Logger.error(TAG, '保存网关配置失败');
        return;
      }

      // 3. 同步到 AppStorage
      AppStorage.set('gatewayBaseUrl', baseUrl);
      AppStorage.set('gatewayWSSUrl', wssUrl);
      AppStorage.set('gatewayHost', this.gatewayHost);
      AppStorage.set('gatewayConfigured', true);
      AppStorage.set('gatewayDiscoveryStatus', 'connecting');

      // 4. 建立 WSS 连接
      WebSocketService.getInstance().init(wssUrl, caPath);
      DeviceViewModel.getInstance().init();

      Logger.info(TAG, '网关配置已保存并已连接');

      this.connectHint = '连接成功！';
      this.connectSuccess = true;
      AppStorage.set('gatewayDiscoveryStatus', 'connected');

      this.isEditing = false;
      this.wasConfigured = true;
      this.savedHost = this.gatewayHost;
      this.savedPort = this.gatewayPort;
      this.savedProtocol = this.gatewayProtocol;

      // 5 秒后提示消失
      setTimeout(() => {
        this.connectHint = '';
      }, 5000);
    } catch (err) {
      this.connectHint = `连接失败: 请检查 IP、端口和协议是否匹配`;
      this.connectSuccess = false;
      Logger.error(TAG, '连接网关失败');
    } finally {
      this.isConnecting = false;
    }
  }

  /**
   * 取消操作
   * - 未配置过网关 → 返回主页
   * - 已配置过网关 → 退回只读模式，恢复原配置
   */
  private handleCancel(): void {
    if (!this.wasConfigured) {
      router.back();
    } else {
      // 恢复保存的配置
      this.gatewayHost = this.savedHost;
      this.gatewayPort = this.savedPort;
      this.gatewayProtocol = this.savedProtocol;
      this.connectHint = '';
      this.connectSuccess = false;
      this.isEditing = false;
    }
  }

  /**
   * 删除网关配置，回到未配置阶段
   *
   * 清空持久化配置 → 断开 WSS/HTTP 连接 → 清除 AppStorage → 切换为编辑模式
   */
  private async clearGatewayConfig(): Promise<void> {
    // 1. 断开现有连接
    WebSocketService.getInstance().disconnect();

    // 2. 清空持久化配置
    const store = UserPreferenceStore.getInstance();
    await store.clearGatewayConfig();

    // 3. 清除 AppStorage 中的网关状态
    AppStorage.set('gatewayConfigured', false);
    AppStorage.set('gatewayHost', '');
    AppStorage.set('gatewayBaseUrl', '');
    AppStorage.set('gatewayWSSUrl', '');
    AppStorage.set('connectionStatus', false);
    AppStorage.set('gatewayDiscoveryStatus', 'discovering');

    // 4. 清除 DeviceViewModel 中的设备列表
    DeviceViewModel.getInstance().destroy();
    DeviceViewModel.getInstance().init();

    // 5. 切换页面状态为编辑模式
    this.gatewayHost = '';
    this.gatewayPort = '3443';
    this.gatewayProtocol = 'https';
    this.wasConfigured = false;
    this.isEditing = true;
    this.connectHint = '配置已删除，请重新配置网关';
    this.connectSuccess = false;

    Logger.info(TAG, '网关配置已删除，回到未配置阶段');

    // 3 秒后提示消失
    setTimeout(() => {
      this.connectHint = '';
    }, 3000);
  }
}
