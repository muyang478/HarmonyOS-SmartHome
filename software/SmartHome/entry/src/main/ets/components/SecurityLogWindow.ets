// ============================================================
// entry/components/SecurityLogWindow.ets
// 安全日志悬浮窗 —— 实时安全事件可视化（可选 UI）
//

//
// 核心职责:
//   1. 订阅 SecurityEventBus 的安全事件
//   2. 以半透明悬浮窗形式展示在页面顶部
//   3. 支持折叠/展开切换
//   4. 按日志级别着色显示
//
// 使用方式:
//   在 Index.ets 构建树中放置 SecurityLogWindow 组件:
//     SecurityLogWindow()
//
//   通过设置页 AppStorage.securityLogEnabled 开关控制显隐。
//
// 注意: 本模块为可选功能，不影响核心业务。
//   安全日志开关关闭时所有业务代码路径均为静默空操作。
// ============================================================

import { SecurityEventBus } from 'common';
import { SecurityLogEntry, SecurityLogLevel } from 'common';

@Component
export struct SecurityLogWindow {
  @State logs: SecurityLogEntry[] = [];
  @State isExpanded: boolean = false;
  @StorageLink('securityLogEnabled') securityLogEnabled: boolean = false;

  private callback: ((entry: SecurityLogEntry) => void) | null = null;

  aboutToAppear(): void {
    if (!this.securityLogEnabled) {
      return;
    }

    const bus = SecurityEventBus.getInstance();
    if (!bus) {
      return;
    }

    // 加载历史日志
    this.logs = bus.getHistory();

    // 订阅新事件
    this.callback = (_entry: SecurityLogEntry) => {
      this.logs = bus.getHistory();
    };
    bus.subscribe(this.callback);
  }

  aboutToDisappear(): void {
    if (this.callback) {
      const bus = SecurityEventBus.getInstance();
      if (bus) {
        bus.unsubscribe(this.callback);
      }
      this.callback = null;
    }
  }

  build() {
    if (!this.securityLogEnabled) {
      return;
    }

    Column() {
      // 标题栏（可折叠）
      Row() {
        Text('🛡 安全审计日志')
          .fontSize(12)
          .fontWeight(FontWeight.Bold)
          .fontColor('#FFD700')

        Blank()

        Text(`${this.logs.length}`)
          .fontSize(11)
          .fontColor('#999')
          .margin({ right: 8 })

        Text(this.isExpanded ? '▼' : '▲')
          .fontSize(11)
          .fontColor('#999')
      }
      .width('100%')
      .padding(8)
      .backgroundColor('rgba(0,0,0,0.85)')
      .onClick(() => {
        this.isExpanded = !this.isExpanded;
      })

      // 日志列表
      if (this.isExpanded) {
        List({ space: 2 }) {
          ForEach(this.logs.slice(0, 50), (log: SecurityLogEntry) => {
            ListItem() {
              Row() {
                Text(this.getLevelIcon(log.level))
                  .fontSize(10)
                  .margin({ right: 4 })

                Column() {
                  Text(log.message)
                    .fontSize(10)
                    .fontColor(this.getLogColor(log.level))
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })

                  Text(this.formatTime(log.timestamp))
                    .fontSize(9)
                    .fontColor('#666')
                }
                .alignItems(HorizontalAlign.Start)
              }
              .width('100%')
              .padding({ left: 8, right: 8, top: 2, bottom: 2 })
            }
          }, (_log: SecurityLogEntry, index: number) => `${index}`)
        }
        .height(200)
        .backgroundColor('rgba(0,0,0,0.75)')
        .scrollBar(BarState.Auto)
      }
    }
    .position({ x: 0, y: 0 })
    .zIndex(9999)
  }

  private getLevelIcon(level: SecurityLogLevel): string {
    switch (level) {
      case SecurityLogLevel.ERROR: return '🔴';
      case SecurityLogLevel.WARN:  return '🟡';
      case SecurityLogLevel.INFO:  return '🔵';
      default:                     return '⚪';
    }
  }

  private getLogColor(level: SecurityLogLevel): string {
    switch (level) {
      case SecurityLogLevel.ERROR: return '#FF4444';
      case SecurityLogLevel.WARN:  return '#FFD700';
      case SecurityLogLevel.INFO:  return '#88CCFF';
      default:                     return '#999999';
    }
  }

  private formatTime(timestamp: number): string {
    const date: Date = new Date(timestamp);
    const hh: string = String(date.getHours()).padStart(2, '0');
    const mm: string = String(date.getMinutes()).padStart(2, '0');
    const ss: string = String(date.getSeconds()).padStart(2, '0');
    return `${hh}:${mm}:${ss}`;
  }
}
