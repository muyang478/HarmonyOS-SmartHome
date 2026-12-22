// ============================================================
// entry/components/ToastManager.ets
// 全局 Toast 通知组件 — 统一的消息提示
//

//
// 核心职责:
//   1. 订阅 EventHub global:toast 事件
//   2. 在页面顶部或底部显示短暂通知
//   3. 支持 info / success / warn / error 四种类型
//   4. 自动消失（默认 3 秒）
//
// 使用方式:
//   在 Index.ets 中放置 ToastManager 组件:
//     ToastManager({ appStorage: AppStorage })
//   在任意位置发送 Toast:
//     EventHub.getInstance().emit(GlobalEvents.TOAST, {
//       type: 'info', message: '设备已上线'
//     });
// ============================================================

import { EventHub, GlobalEvents, ToastData, Logger } from 'common';

const TAG = 'ToastManager';

/** Toast 默认显示时长（毫秒） */
const DEFAULT_DURATION = 3000;

/**
 * 全局 Toast 管理器
 *
 * 放置在 Index.ets 构建树的顶层，订阅全局 Toast 事件。
 * 同一时间只显示一条 Toast。
 */
@Component
export struct ToastManager {
  @State visible: boolean = false;
  @State message: string = '';
  @State toastType: string = 'info';
  @State currentDuration: number = DEFAULT_DURATION;

  private timer: number | null = null;
  private toastCallback: ((data: ESObject) => void) | null = null;

  aboutToAppear(): void {
    this.toastCallback = (data: ESObject) => {
      const toast = data as ToastData;
      this.show(toast.type || 'info', toast.message, toast.duration || DEFAULT_DURATION);
    };
    EventHub.getInstance().on(GlobalEvents.TOAST, this.toastCallback);
  }

  aboutToDisappear(): void {
    if (this.toastCallback) {
      EventHub.getInstance().off(GlobalEvents.TOAST, this.toastCallback);
    }
    if (this.timer !== null) {
      clearTimeout(this.timer);
      this.timer = null;
    }
  }

  /**
   * 显示 Toast
   */
  show(type: string, message: string, duration: number = DEFAULT_DURATION): void {
    // 清除之前的定时器
    if (this.timer !== null) {
      clearTimeout(this.timer);
    }

    this.toastType = type;
    this.message = message;
    this.currentDuration = duration;
    this.visible = true;

    // 自动隐藏
    this.timer = setTimeout(() => {
      this.visible = false;
      this.timer = null;
    }, duration);
  }

  /**
   * 手动隐藏
   */
  hide(): void {
    this.visible = false;
    if (this.timer !== null) {
      clearTimeout(this.timer);
      this.timer = null;
    }
  }

  build() {
    if (this.visible) {
      Column() {
        Row({ space: 8 }) {
          // 类型图标
          Text(this.getIcon())
            .fontSize(16)

          // 消息文本
          Text(this.message)
            .fontSize(14)
            .fontColor('#FFFFFF')
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
        }
        .width('90%')
        .padding({ left: 16, right: 16, top: 12, bottom: 12 })
        .borderRadius(8)
        .backgroundColor(this.getBackgroundColor())
        .shadow({
          radius: 8,
          color: '#00000020',
          offsetX: 0,
          offsetY: 2,
        })
        .onClick(() => {
          this.hide();
        })
      }
      .width('100%')
      .position({ x: 0, y: 80 })
      .alignItems(HorizontalAlign.Center)
      .zIndex(9999)
      .transition(
        TransitionEffect.OPACITY
          .animation({ duration: 300 })
      )
    }
  }

  private getIcon(): string {
    switch (this.toastType) {
      case 'success': return '✓';
      case 'error':   return '✕';
      case 'warn':    return '!';
      default:        return 'i';
    }
  }

  private getBackgroundColor(): string {
    switch (this.toastType) {
      case 'success': return '#4CAF50E6';
      case 'error':   return '#FF4444E6';
      case 'warn':    return '#FF9800E6';
      default:        return '#333333E6';
    }
  }
}
