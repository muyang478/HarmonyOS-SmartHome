// ============================================================
// common/network/WSSEventHandler.ets
// WSS 事件分发器
//

//
// 将网关推送的 WSS 事件分发到对应的 EventHub 通道：
//   INITIAL_SYNC        → device:initial_sync
//   DEVICE_STATE_CHANGED → device:state_changed
//   DEVICE_STATUS_CHANGED → device:status_changed
//   DEVICE_REGISTERED    → device:registered
//
// ViewModel 通过 EventHub 订阅对应事件，更新 @State 驱动 UI 刷新。
// ============================================================

import { WSSEvent, WSSEventData } from './NetworkTypes';
import { Logger } from '../utils/Logger';
import { EventHub } from '../utils/EventHub';

const TAG = 'WSSEventHandler';

export class WSSEventHandler {
  /**
   * 分发 WSS 事件到对应的 EventHub / AppStorage
   *
   * @param event 网关推送的 WSS 事件信封
   */
  dispatch(event: WSSEvent): void {
    const data: WSSEventData = event.data;

    switch (event.eventType) {
      case 'INITIAL_SYNC':
        // WSS 连接建立后，网关推送全量设备列表
        Logger.info(TAG, `初始同步: ${data.devices?.length || 0} 台设备`);
        EventHub.getInstance().emit('device:initial_sync', {
          devices: data.devices || [],
        });
        break;

      case 'DEVICE_STATE_CHANGED':
        // 设备状态变更（传感器数据 / 开关状态 / 属性变化）
        EventHub.getInstance().emit('device:state_changed', {
          deviceId: data.deviceId,
          state: data.state,
          updateTime: data.updateTime,
        });
        break;

      case 'DEVICE_STATUS_CHANGED':
        // 设备上下线通知
        EventHub.getInstance().emit('device:status_changed', {
          deviceId: data.deviceId,
          online: data.online,
          reason: data.reason,
          updateTime: data.updateTime,
        });
        break;

      case 'DEVICE_REGISTERED':
        // 新设备注册通知（广播给所有 WSS 客户端）
        Logger.info(TAG, '新设备注册');
        EventHub.getInstance().emit('device:registered', {
          deviceId: data.deviceId,
        });
        break;

      case 'DEVICE_REMOVED':
        // 设备删除通知（广播给所有 WSS 客户端）
        Logger.info(TAG, '设备已删除');
        EventHub.getInstance().emit('device:removed', {
          deviceId: data.deviceId,
        });
        break;

      default:
        Logger.warn(TAG, `未知事件类型: ${event.eventType}`);
    }
  }
}
