// ============================================================
// entry/pages/SettingsPage.ets
// 设置页 — CA 证书管理、安全日志开关、设备缓存管理
//

//
// 核心功能:
//   1. 配置入口：网关（跳转 GatewayConfigPage）
//   2. CA 证书文件状态查看
//   3. 安全日志开关
//   4. 设备缓存管理
// ============================================================

import { router } from '@kit.ArkUI';
import {
  UserPreferenceStore,
  StorageKeys,
  Logger,
} from 'common';
import { ConnectionIndicator } from '../components/ConnectionIndicator';

const TAG = 'SettingsPage';

@Entry
@Component
export struct SettingsPage {
  /** 网关配置摘要 */
  @State gatewaySummary: string = '';

  aboutToAppear(): void {
    this.loadSettings();
  }

  onPageShow(): void {
    this.loadSettings();
  }

  /**
   * 从持久化存储加载设置
   */
  private async loadSettings(): Promise<void> {
    const store = UserPreferenceStore.getInstance();
    const host = await store.getString(StorageKeys.GATEWAY_HOST, '');

    if (host) {
      const baseUrl = await store.getString(StorageKeys.GATEWAY_BASE_URL, '');
      const portMatch = baseUrl.match(/:(\d+)$/);
      const port = portMatch ? portMatch[1] : '3000';
      this.gatewaySummary = `${host}:${port}`;
    } else {
      this.gatewaySummary = '未配置';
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

        Blank()

        Text('设置')
          .fontSize(18)
          .fontWeight(FontWeight.Bold)

        Blank()

        // 连接状态指示器
        ConnectionIndicator({ showLabel: false })
      }
      .width('100%')
      .padding({ left: 8, right: 12, top: 18, bottom: 18 })
      .flexShrink(0)

      Divider()
        .strokeWidth(0.5)
        .color('#E0E0E0')

      // ---- 内容区 ----
      Scroll() {
        Column() {

          // ========================================
          // 配置
          // ========================================
          this.SectionHeader('配置')

          Column() {
            Row() {
              Text('网关')
                .fontSize(15)
                .fontColor('#333333')
                .layoutWeight(1)

              Text(this.gatewaySummary)
                .fontSize(13)
                .fontColor('#999999')
                .margin({ right: 8 })

              Text('›')
                .fontSize(18)
                .fontColor('#CCCCCC')
            }
            .width('100%')
            .padding(16)
            .onClick(() => {
              router.pushUrl({ url: 'pages/GatewayConfigPage' });
            })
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

          // ========================================
          // 安全设置
          // ========================================
          this.SectionHeader('安全设置')

          Column() {
            // CA 证书状态
            Row() {
              Text('CA 根证书')
                .fontSize(15)
                .fontColor('#333333')
                .layoutWeight(1)

              Text('已预置')
                .fontSize(13)
                .fontColor('#4CAF50')
            }
            .width('100%')
            .padding(16)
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

          // ========================================
          // 关于
          // ========================================
          this.SectionHeader('关于')

          Column() {
            Row() {
              Text('应用版本')
                .fontSize(15)
                .fontColor('#333333')
                .layoutWeight(1)

              Text('1.0.0')
                .fontSize(14)
                .fontColor('#999999')
            }
            .width('100%')
            .padding(16)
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

          // 底部留白
          Blank().height(24)
        }
        .width('100%')
        .padding({ left: 16, right: 16 })
        .alignItems(HorizontalAlign.Start)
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
      .padding({ left: 4, top: 20, bottom: 8 })
      .width('100%')
  }
}
