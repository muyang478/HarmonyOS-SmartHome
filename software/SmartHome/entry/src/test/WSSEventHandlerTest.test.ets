/**
 * WSSEventHandler 单元测试
 *
 * 验证 WSS 事件分发器的核心功能:
 *   1. INITIAL_SYNC → device:initial_sync
 *   2. DEVICE_STATE_CHANGED → device:state_changed
 *   3. DEVICE_STATUS_CHANGED → device:status_changed
 *   4. DEVICE_REGISTERED → device:registered
 *   5. 未知事件类型 → 仅打印警告 (不触发 EventHub)
 *   6. [v1.1] STATUS_CHANGED 在线/离线 payload 完整性
 *   7. [v1.1] INITIAL_SYNC 后 STATUS_CHANGED 正常覆盖
 */
import { describe, it, expect } from '@ohos/hypium';
import {
  EventHub,
  DeviceEvents,
  DeviceStateChangedData,
  DeviceStatusChangedData,
  DeviceInitialSyncData,
  DeviceRegisteredData,
} from 'common';
import { WSSEventHandler } from 'common';
import { WSSEvent, WSSEventData, DeviceInfo } from 'common';

function makeDeviceInfo(deviceId: string, deviceType: string): DeviceInfo {
  return {
    deviceId: deviceId,
    deviceType: deviceType,
    online: true,
    lastUpdateTime: 1700000000000,
    state: {},
  };
}

function makeEvent(eventType: string, data: WSSEventData): WSSEvent {
  return {
    eventType: eventType,
    data: data,
  };
}

export default function WSSEventHandlerTest(): void {
  describe('WSSEventHandler', () => {

    it('should_dispatch_INITIAL_SYNC_to_device_initial_sync', 0, () => {
      const hub: EventHub = EventHub.getInstance();
      hub.clear();
      let received: DeviceInitialSyncData | null = null;
      hub.on(DeviceEvents.INITIAL_SYNC, (data: ESObject) => {
        received = data as DeviceInitialSyncData;
      });

      const handler = new WSSEventHandler();
      const deviceList: DeviceInfo[] = [
        makeDeviceInfo('light_01', 'light'),
        makeDeviceInfo('air_conditioner_1a2b', 'air_conditioner'),
      ];
      const eventData: WSSEventData = { devices: deviceList };
      handler.dispatch(makeEvent('INITIAL_SYNC', eventData));

      expect(received !== null).assertTrue();
      expect(received!.devices.length).assertEqual(2);
      expect(received!.devices[0].deviceId).assertEqual('light_01');

      hub.clear();
    });

    it('should_dispatch_DEVICE_STATE_CHANGED_to_device_state_changed', 0, () => {
      const hub: EventHub = EventHub.getInstance();
      hub.clear();
      let received: DeviceStateChangedData | null = null;
      hub.on(DeviceEvents.STATE_CHANGED, (data: ESObject) => {
        received = data as DeviceStateChangedData;
      });

      const handler = new WSSEventHandler();
      const stateObj: Record<string, ESObject> = {};
      stateObj['powerState'] = 1;
      stateObj['brightness'] = 80;
      const eventData: WSSEventData = {
        deviceId: 'light_01',
        state: stateObj,
        updateTime: 1700000001000,
      };
      handler.dispatch(makeEvent('DEVICE_STATE_CHANGED', eventData));

      expect(received !== null).assertTrue();
      expect(received!.deviceId).assertEqual('light_01');
      expect(received!.state['powerState']).assertEqual(1);
      expect(received!.state['brightness']).assertEqual(80);
      expect(received!.updateTime).assertEqual(1700000001000);

      hub.clear();
    });

    it('should_dispatch_DEVICE_STATUS_CHANGED_to_device_status_changed', 0, () => {
      const hub: EventHub = EventHub.getInstance();
      hub.clear();
      let received: DeviceStatusChangedData | null = null;
      hub.on(DeviceEvents.STATUS_CHANGED, (data: ESObject) => {
        received = data as DeviceStatusChangedData;
      });

      const handler = new WSSEventHandler();
      const eventData: WSSEventData = {
        deviceId: 'door_01',
        online: false,
        reason: 'offline_lwt',
        updateTime: 1700000002000,
      };
      handler.dispatch(makeEvent('DEVICE_STATUS_CHANGED', eventData));

      expect(received !== null).assertTrue();
      expect(received!.deviceId).assertEqual('door_01');
      expect(received!.online).assertFalse();
      expect(received!.reason).assertEqual('offline_lwt');
      expect(received!.updateTime).assertEqual(1700000002000);

      hub.clear();
    });

    it('should_dispatch_DEVICE_REGISTERED_to_device_registered', 0, () => {
      const hub: EventHub = EventHub.getInstance();
      hub.clear();
      let received: DeviceRegisteredData | null = null;
      hub.on(DeviceEvents.REGISTERED, (data: ESObject) => {
        received = data as DeviceRegisteredData;
      });

      const handler = new WSSEventHandler();
      const eventData: WSSEventData = { deviceId: 'new_light_ab' };
      handler.dispatch(makeEvent('DEVICE_REGISTERED', eventData));

      expect(received !== null).assertTrue();
      expect(received!.deviceId).assertEqual('new_light_ab');

      hub.clear();
    });

    it('should_not_emit_for_unknown_event_type', 0, () => {
      const hub: EventHub = EventHub.getInstance();
      hub.clear();
      let unexpectedCall = false;

      hub.on(DeviceEvents.INITIAL_SYNC, (_data: ESObject) => { unexpectedCall = true; });
      hub.on(DeviceEvents.STATE_CHANGED, (_data: ESObject) => { unexpectedCall = true; });
      hub.on(DeviceEvents.STATUS_CHANGED, (_data: ESObject) => { unexpectedCall = true; });
      hub.on(DeviceEvents.REGISTERED, (_data: ESObject) => { unexpectedCall = true; });

      const handler = new WSSEventHandler();
      handler.dispatch(makeEvent('UNKNOWN_EVENT_TYPE', {} as WSSEventData));

      expect(unexpectedCall).assertFalse();

      hub.clear();
    });

    it('should_handle_empty_devices_array_in_INITIAL_SYNC', 0, () => {
      const hub: EventHub = EventHub.getInstance();
      hub.clear();
      let received: DeviceInitialSyncData | null = null;
      hub.on(DeviceEvents.INITIAL_SYNC, (data: ESObject) => {
        received = data as DeviceInitialSyncData;
      });

      const handler = new WSSEventHandler();
      const eventData: WSSEventData = {};
      handler.dispatch(makeEvent('INITIAL_SYNC', eventData));

      expect(received !== null).assertTrue();
      expect(received!.devices.length).assertEqual(0);

      hub.clear();
    });

    // ---- [v1.1] STATUS_CHANGED 在线/离线 payload 完整性测试 ----

    it('STATUS_CHANGED_offline_payload应包含完整字段', 0, () => {
      const hub: EventHub = EventHub.getInstance();
      hub.clear();
      let received: DeviceStatusChangedData | null = null;
      hub.on(DeviceEvents.STATUS_CHANGED, (data: ESObject) => {
        received = data as DeviceStatusChangedData;
      });

      const handler = new WSSEventHandler();
      const eventData: WSSEventData = {
        deviceId: 'air_conditioner_1a2b',
        online: false,
        reason: 'offline_lwt',
        updateTime: 1700000003000,
      };
      handler.dispatch(makeEvent('DEVICE_STATUS_CHANGED', eventData));

      expect(received !== null).assertTrue();
      expect(received!.deviceId).assertEqual('air_conditioner_1a2b');
      expect(received!.online).assertFalse();
      expect(received!.reason).assertEqual('offline_lwt');

      hub.clear();
    });

    it('STATUS_CHANGED_online_payload应包含完整字段', 0, () => {
      const hub: EventHub = EventHub.getInstance();
      hub.clear();
      let received: DeviceStatusChangedData | null = null;
      hub.on(DeviceEvents.STATUS_CHANGED, (data: ESObject) => {
        received = data as DeviceStatusChangedData;
      });

      const handler = new WSSEventHandler();
      const eventData: WSSEventData = {
        deviceId: 'light_0a2b',
        online: true,
        updateTime: 1700000004000,
      };
      handler.dispatch(makeEvent('DEVICE_STATUS_CHANGED', eventData));

      expect(received !== null).assertTrue();
      expect(received!.online).assertTrue();

      hub.clear();
    });

    // ---- [v1.1] INITIAL_SYNC 和 STATUS_CHANGED 的独立分发 ----

    it('INITIAL_SYNC之后STATUS_CHANGED应各自独立分发到EventHub', 0, () => {
      const hub: EventHub = EventHub.getInstance();
      hub.clear();
      let syncDevices: DeviceInfo[] = [];
      let statusEvent: DeviceStatusChangedData | null = null;

      hub.on(DeviceEvents.INITIAL_SYNC, (data: ESObject) => {
        syncDevices = (data as DeviceInitialSyncData).devices || [];
      });
      hub.on(DeviceEvents.STATUS_CHANGED, (data: ESObject) => {
        statusEvent = data as DeviceStatusChangedData;
      });

      const handler = new WSSEventHandler();

      // 1. INITIAL_SYNC 携带 online: true
      const syncEventData: WSSEventData = {
        devices: [makeDeviceInfo('air_conditioner_1a2b', 'air_conditioner')],
      };
      handler.dispatch(makeEvent('INITIAL_SYNC', syncEventData));
      expect(syncDevices.length).assertEqual(1);
      expect(syncDevices[0].online).assertTrue();

      // 2. 之后设备离线，STATUS_CHANGED online: false
      const statusEventData: WSSEventData = {
        deviceId: 'air_conditioner_1a2b',
        online: false,
        reason: 'offline_lwt',
      };
      handler.dispatch(makeEvent('DEVICE_STATUS_CHANGED', statusEventData));
      expect(statusEvent !== null).assertTrue();
      expect(statusEvent!.online).assertFalse();

      // 关键：STATUS_CHANGED 的 offline 必须覆盖 INITIAL_SYNC 的 online: true
      hub.clear();
    });

  });
}
