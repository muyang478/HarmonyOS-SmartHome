// ============================================================
// entry/components/ServicePanel.ets
// 服务调用操作面板 — 设备服务/动作触发 UI
//

//
// 核心职责:
//   1. 展示设备可用服务列表
//   2. 每项服务提供触发按钮或参数表单
//   3. 调用 DeviceViewModel.sendAction() 下发控制指令
//
// 使用方式:
//   ServicePanel({ services: model.services, deviceId: 'light_01' })
// ============================================================

import {
  ServiceDef,
  ParamDef,
  PropertyType,
  Logger,
} from 'common';
import { DeviceViewModel } from '../viewmodel/DeviceViewModel';

const TAG = 'ServicePanel';

@Component
export struct ServicePanel {
  @Prop services: ServiceDef[] = [];
  @Prop deviceId: string = '';
  @State isExecuting: boolean = false;
  @State executingServiceId: string = '';

  build() {
    if (this.services.length === 0) {
      return;
    }

    Column() {
      // 服务区域标题
      Text('服务控制')
        .fontSize(14)
        .fontColor('#999999')
        .padding({ left: 16, top: 12, bottom: 4 })
        .width('100%')

      ForEach(this.services, (service: ServiceDef) => {
        this.ServiceItem(service)
      }, (service: ServiceDef) => service.id)
    }
  }

  @Builder ServiceItem(service: ServiceDef) {
    Row() {
      // 服务信息
      Column() {
        Text(service.name)
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor('#333333')
        if (service.desc) {
          Text(service.desc)
            .fontSize(12)
            .fontColor('#999999')
            .padding({ top: 2 })
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      // 执行按钮
      Button(this.isExecuting && this.executingServiceId === service.id ? '执行中...' : '执行')
        .fontSize(13)
        .backgroundColor(this.isExecuting ? '#CCCCCC' : '#4A90D9')
        .fontColor(Color.White)
        .borderRadius(6)
        .enabled(!this.isExecuting)
        .onClick(() => {
          this.executeService(service);
        })
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 10, bottom: 10 })
    .backgroundColor('#FFFFFF')
    .borderRadius(8)
    .margin({ bottom: 4 })
  }

  /**
   * 执行服务（发送控制指令）
   */
  private async executeService(service: ServiceDef): Promise<void> {
    this.isExecuting = true;
    this.executingServiceId = service.id;

    try {
      // 构建参数（使用默认值填充必填参数）
      const params = this.buildDefaultParams(service);

      await DeviceViewModel.getInstance().sendAction(
        this.deviceId,
        service.id,
        params
      );

      Logger.info(TAG, '服务调用成功');
    } catch (err) {
      Logger.error(TAG, '服务调用失败');
    } finally {
      this.isExecuting = false;
      this.executingServiceId = '';
    }
  }

  /**
   * 使用默认值构建服务参数
   */
  private buildDefaultParams(service: ServiceDef): Record<string, ESObject> {
    const params: Record<string, ESObject> = {};
    for (const paramDef of service.params) {
      if (paramDef.required) {
        params[paramDef.id] = this.getDefaultValue(paramDef);
      }
    }
    return params;
  }

  /**
   * 获取参数类型的默认值
   */
  private getDefaultValue(paramDef: ParamDef): ESObject {
    if (paramDef.defaultValue !== undefined && paramDef.defaultValue !== null) {
      return paramDef.defaultValue;
    }

    switch (paramDef.type) {
      case PropertyType.BOOL:
        return false;
      case PropertyType.INT:
      case PropertyType.FLOAT:
      case PropertyType.RANGE:
        return paramDef.min ?? 0;
      case PropertyType.ENUM:
        return paramDef.enumValues && paramDef.enumValues.length > 0
          ? paramDef.enumValues[0].value
          : '';
      case PropertyType.STRING:
      default:
        return '';
    }
  }
}
