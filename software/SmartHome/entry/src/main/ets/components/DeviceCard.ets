// ============================================================
// entry/components/DeviceCard.ets
// 设备卡片容器 — 设备列表展示的核心组件
//

//
// 展示设备图标、名称、在线状态。
// 点击可跳转 DeviceDetailPage。
// ============================================================

import {
  ThingModelRegistry,
  ThingModelDef,
} from 'common';
import { router } from '@kit.ArkUI';

@Component
export struct DeviceCard {
  @Prop deviceId: string = '';
  @Prop deviceType: string = '';
  @Prop deviceName: string = '';
  @Prop isOnline: boolean = false;
  @Prop deviceRoom: string = '';

  build() {
    Row() {
      // 设备类型图标
      Text(this.getDeviceIcon())
        .fontSize(32)
        .margin({ left: 12, right: 12 })

      // 设备信息
      Column() {
        // 设备名称
        Text(this.getDisplayName())
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor('#333333')

        // 房间（未设置时显示为空）
        Text(this.getRoomText())
          .fontSize(12)
          .fontColor('#999999')
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      .height(56)
      .justifyContent(FlexAlign.Center)

      // 右侧：状态指示（圆点 + 文字）+ 箭头
      Row({ space: 4 }) {
        Circle({ width: 8, height: 8 })
          .fill(this.isOnline ? '#4CAF50' : '#CCCCCC')
        Text(this.isOnline ? '在线' : '离线')
          .fontSize(12)
          .fontColor('#999999')
      }
      .alignItems(VerticalAlign.Center)

      // 右侧箭头
      Text('›')
        .fontSize(24)
        .fontColor('#CCCCCC')
        .margin({ left: 6, right: 12 })
    }
    .width('100%')
    .height(72)
    .backgroundColor('#FFFFFF')
    .borderRadius(12)
    .shadow({
      radius: 4,
      color: '#00000010',
      offsetX: 0,
      offsetY: 2,
    })
    .onClick(() => {
      this.navigateToDetail();
    })
    .opacity(this.isOnline ? 1.0 : 0.4)
  }

  /**
   * 跳转到设备详情页
   */
  private navigateToDetail(): void {
    router.pushUrl({
      url: 'pages/DeviceDetailPage',
      params: { deviceId: this.deviceId },
    });
  }

  /**
   * 获取设备图标
   */
  private getDeviceIcon(): string {
    const registry = ThingModelRegistry.getInstance();
    const model: ThingModelDef = registry.getModel(this.deviceType);
    return model.icon || '📦';
  }

  /**
   * 获取展示名称
   *
   * 优先使用用户自定义名称；未设置时根据 deviceType 映射中文名。
   * 映射逻辑与 DeviceScanPage 保持一致：
   *   light → 智能灯, door → 智能门锁, air_conditioner → 智能空调,
   *   temp_humidity → 温湿度传感器
   */
  private getDisplayName(): string {
    if (this.deviceName && this.deviceName !== this.deviceId) {
      // 用户自定义名称
      return this.deviceName;
    }
    return this.getChineseNameForType();
  }

  /**
   * 根据 deviceType 获取中文名称，并附加 MAC 后缀
   *
   * deviceId 格式为 "{type}_{mac}"，如 "light_0a2b"，
   * 提取最后一段转大写作为括号中的标识。
   * 输出示例: "智能灯 (0A2B)"
   */
  private getChineseNameForType(): string {
    const chineseName: string = this.getChineseNameOnly();
    const macSuffix: string = this.extractMacFromDeviceId();
    if (macSuffix) {
      return `${chineseName} (${macSuffix})`;
    }
    return chineseName;
  }

  /**
   * 从 deviceId 中提取 MAC 后缀
   *
   * "light_0a2b" → "0A2B"
   * "temp_humidity_ff01" → "FF01"
   */
  private extractMacFromDeviceId(): string {
    const lastIdx: number = this.deviceId.lastIndexOf('_');
    if (lastIdx < 0) {
      return '';
    }
    return this.deviceId.substring(lastIdx + 1).toUpperCase();
  }

  /**
   * 仅返回中文名（不带 MAC）
   */
  private getChineseNameOnly(): string {
    switch (this.deviceType) {
      case 'light':          return '智能灯';
      case 'door':           return '智能门锁';
      case 'air_conditioner': return '智能空调';
      case 'temp_humidity':  return '温湿度传感器';
      default:               return this.deviceId;
    }
  }

  /**
   * 获取房间文本（未设置时为空）
   */
  private getRoomText(): string {
    if (!this.deviceRoom || this.deviceRoom === '默认房间') {
      return '';
    }
    return this.deviceRoom;
  }
}
