// ============================================================
// entry/components/GatewayCard.ets
// 网关状态展示区 — 主页顶部区域，非卡片式扁平展示
//
// 三种视觉状态:
//   - 已配置 + 在线: 显示网关 IP:端口 + 绿色"在线"标签
//   - 已配置 + 离线: 显示网关 IP:端口 + 红色"离线"标签
//   - 未配置:       显示"未配置网关"提示
//
// 点击跳转到 SettingsPage 进行网关配置。
// ============================================================

import { router } from '@kit.ArkUI';

@Component
export struct GatewayCard {
  @StorageLink('gatewayConfigured') gatewayConfigured: boolean = false;
  @StorageLink('gatewayHost') gatewayHost: string = '';
  @StorageLink('gatewayBaseUrl') gatewayBaseUrl: string = '';
  @StorageLink('connectionStatus') connectionStatus: boolean = false;
  @StorageLink('networkMode') networkMode: string = 'LAN_PREFERRED';

  /**
   * 从 gatewayBaseUrl 中提取端口号
   */
  private extractPort(): string {
    const match = this.gatewayBaseUrl.match(/:(\d+)$/);
    return match ? match[1] : '-';
  }

  /**
   * 根据连接状态和网络模式返回状态标签文字
   */
  private getConnectionLabel(): string {
    if (this.networkMode === 'PROBING_CLOUD') {
      return '检测中…';
    }
    if (!this.connectionStatus) {
      return '未连接';
    }
    if (this.networkMode === 'CLOUD_ACTIVE') {
      return '云端在线';
    }
    return '在线';
  }

  build() {
    // 外层 — 灰色底，与分隔条带外层同色
    Column() {
      // 内层 — 保持现有白色背景
      Row() {
        if (this.gatewayConfigured) {
          // 状态指示灯
          Circle({ width: 10, height: 10 })
            .fill(this.networkMode === 'PROBING_CLOUD' ? '#FF9800'
              : (this.connectionStatus ? '#4CAF50' : '#FF4444'))
            .margin({ right: 10 })

          // 网关信息
          Column() {
            Text(`网关: ${this.gatewayHost}:${this.extractPort()}`)
              .fontSize(15)
              .fontWeight(FontWeight.Medium)
              .fontColor('#333333')

            Text(this.getConnectionLabel())
              .fontSize(12)
              .fontColor(this.networkMode === 'PROBING_CLOUD' ? '#FF9800'
                : (this.connectionStatus ? '#4CAF50' : '#FF4444'))
              .margin({ top: 2 })
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          // 配置入口
          Text('›')
            .fontSize(22)
            .fontColor('#CCCCCC')
        } else {
          // 未配置状态
          Column() {
            Text('网关未配置')
              .fontSize(15)
              .fontWeight(FontWeight.Medium)
              .fontColor('#999999')

            Text('点击配置 →')
              .fontSize(12)
              .fontColor('#BBBBBB')
              .margin({ top: 2 })
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          Text('›')
            .fontSize(22)
            .fontColor('#CCCCCC')
        }
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 18, bottom: 18 })
      .backgroundColor('#FFFFFF')
      .borderRadius(6)
      .onClick(() => {
        router.pushUrl({ url: 'pages/GatewayConfigPage' });
      })
    }
    .width('100%')
    .padding({ left: 4, right: 4, top: 3, bottom: 5 })
    .backgroundColor('#E8E8E8')
  }
}
