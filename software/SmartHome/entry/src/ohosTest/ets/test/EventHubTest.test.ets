/**
 * EventHub 单元测试
 *
 * 验证事件总线的核心功能:
 *   1. on() + emit() → 发布/订阅基本流程
 *   2. once() → 一次性事件（触发后自动取消）
 *   3. off() → 取消订阅（指定回调 / 全部）
 *   4. 多监听器 → 多个回调同时触发
 *   5. 异常隔离 → 单个回调异常不影响其他监听器
 *   6. clear() → 清空所有订阅
 *   7. 事件常量 → DeviceEvents / GlobalEvents 正确使用
 *
 * 运行方式: DevEco Studio → 右键 entry → Run 'OhosTest'
 */
import { describe, it, expect } from '@ohos/hypium';
import {
  EventHub,
  DeviceEvents,
  GatewayEvents,
  GlobalEvents,
  DeviceStateChangedData,
  ToastData,
} from 'common';

function makeStateObj(entries: [string, ESObject][]): Record<string, ESObject> {
  const obj: Record<string, ESObject> = {};
  for (let i: number = 0; i < entries.length; i++) {
    const entry: [string, ESObject] = entries[i];
    obj[entry[0]] = entry[1];
  }
  return obj;
}

function resetHub(): void {
  EventHub.getInstance().clear();
}

export default function EventHubTest(): void {
  describe('EventHub', () => {

    it('should_deliver_event_to_subscribed_callback', 0, () => {
      resetHub();
      const hub: EventHub = EventHub.getInstance();
      let receivedData: ESObject | null = null;
      hub.on('test:event', (data: ESObject) => {
        receivedData = data;
      });
      const msgPayload: ESObject = { message: 'hello' };
      hub.emit('test:event', msgPayload);
      expect(receivedData !== null).assertTrue();
      const recData: ESObject = receivedData!;
      expect(recData['message']).assertEqual('hello');
    });

    it('should_silently_ignore_emit_with_no_listeners', 0, () => {
      resetHub();
      const hub: EventHub = EventHub.getInstance();
      const dummyPayload: ESObject = { key: 'val' };
      hub.emit('no:listener', dummyPayload);
      expect(true).assertTrue();
    });

    it('should_trigger_once_callback_only_once', 0, () => {
      resetHub();
      const hub: EventHub = EventHub.getInstance();
      let callCount: number = 0;
      hub.once('test:once', (_data: ESObject) => {
        callCount++;
      });
      const payload1: ESObject = { v: 1 };
      const payload2: ESObject = { v: 2 };
      const payload3: ESObject = { v: 3 };
      hub.emit('test:once', payload1);
      hub.emit('test:once', payload2);
      hub.emit('test:once', payload3);
      expect(callCount).assertEqual(1);
    });

    it('should_handle_mixed_once_and_on_listeners', 0, () => {
      resetHub();
      const hub: EventHub = EventHub.getInstance();
      let regularCount: number = 0;
      let onceCount: number = 0;
      hub.on('test:mixed', (_data: ESObject) => { regularCount++; });
      hub.on('test:mixed', (_data: ESObject) => { regularCount++; });
      hub.once('test:mixed', (_data: ESObject) => { onceCount++; });
      const emptyPayload: ESObject = {};
      hub.emit('test:mixed', emptyPayload);
      expect(regularCount).assertEqual(2);
      expect(onceCount).assertEqual(1);
      hub.emit('test:mixed', emptyPayload);
      expect(regularCount).assertEqual(4);
      expect(onceCount).assertEqual(1);
    });

    it('should_unsubscribe_specific_callback', 0, () => {
      resetHub();
      const hub: EventHub = EventHub.getInstance();
      let countA: number = 0;
      let countB: number = 0;
      const cbA: (data: ESObject) => void = (_data: ESObject) => { countA++; };
      const cbB: (data: ESObject) => void = (_data: ESObject) => { countB++; };
      hub.on('test:off', cbA);
      hub.on('test:off', cbB);
      const emptyPayload: ESObject = {};
      hub.emit('test:off', emptyPayload);
      expect(countA).assertEqual(1);
      expect(countB).assertEqual(1);
      hub.off('test:off', cbA);
      hub.emit('test:off', emptyPayload);
      expect(countA).assertEqual(1);
      expect(countB).assertEqual(2);
    });

    it('should_unsubscribe_all_callbacks_for_event', 0, () => {
      resetHub();
      const hub: EventHub = EventHub.getInstance();
      let count: number = 0;
      hub.on('test:offAll', (_data: ESObject) => { count++; });
      hub.on('test:offAll', (_data: ESObject) => { count++; });
      hub.once('test:offAll', (_data: ESObject) => { count++; });
      hub.off('test:offAll');
      const emptyPayload: ESObject = {};
      hub.emit('test:offAll', emptyPayload);
      expect(count).assertEqual(0);
    });

    it('should_isolate_callback_errors', 0, () => {
      resetHub();
      const hub: EventHub = EventHub.getInstance();
      let normalCount: number = 0;
      hub.on('test:error', (_data: ESObject) => {
        throw new Error('故意抛出异常');
      });
      hub.on('test:error', (_data: ESObject) => {
        normalCount++;
      });
      const emptyPayload: ESObject = {};
      hub.emit('test:error', emptyPayload);
      expect(normalCount).assertEqual(1);
    });

    it('should_clear_all_listeners', 0, () => {
      resetHub();
      const hub: EventHub = EventHub.getInstance();
      let count: number = 0;
      hub.on('event:a', (_data: ESObject) => { count++; });
      hub.on('event:b', (_data: ESObject) => { count++; });
      hub.once('event:c', (_data: ESObject) => { count++; });
      hub.clear();
      const emptyPayload: ESObject = {};
      hub.emit('event:a', emptyPayload);
      hub.emit('event:b', emptyPayload);
      hub.emit('event:c', emptyPayload);
      expect(count).assertEqual(0);
    });

    it('should_report_listener_count', 0, () => {
      resetHub();
      const hub: EventHub = EventHub.getInstance();
      expect(hub.listenerCount('test:count')).assertEqual(0);
      hub.on('test:count', (_data: ESObject) => {});
      expect(hub.listenerCount('test:count')).assertEqual(1);
      hub.on('test:count', (_data: ESObject) => {});
      expect(hub.listenerCount('test:count')).assertEqual(2);
      hub.once('test:count', (_data: ESObject) => {});
      expect(hub.listenerCount('test:count')).assertEqual(3);
    });

    it('should_work_with_DeviceEvents_constants', 0, () => {
      resetHub();
      const hub: EventHub = EventHub.getInstance();
      let received: DeviceStateChangedData | null = null;
      hub.on(DeviceEvents.STATE_CHANGED, (data: ESObject) => {
        received = data as DeviceStateChangedData;
      });
      const stateObj: Record<string, ESObject> = makeStateObj([['powerState', true]]);
      const payload: DeviceStateChangedData = {
        deviceId: 'light_01',
        state: stateObj,
        updateTime: 1700000000000,
      };
      hub.emit(DeviceEvents.STATE_CHANGED, payload);
      expect(received !== null).assertTrue();
      expect(received!.deviceId).assertEqual('light_01');
      expect(received!.state['powerState']).assertEqual(true);
    });

    it('should_work_with_GlobalEvents_constants', 0, () => {
      resetHub();
      const hub: EventHub = EventHub.getInstance();
      let received: ToastData | null = null;
      hub.on(GlobalEvents.TOAST, (data: ESObject) => {
        received = data as ToastData;
      });
      const toastPayload: ToastData = {
        type: 'error',
        message: '网络错误',
      };
      hub.emit(GlobalEvents.TOAST, toastPayload);
      expect(received !== null).assertTrue();
      expect(received!.type).assertEqual('error');
      expect(received!.message).assertEqual('网络错误');
    });

    it('should_clear_specific_event_only', 0, () => {
      resetHub();
      const hub: EventHub = EventHub.getInstance();
      let countA: number = 0;
      let countB: number = 0;
      hub.on('event:a', (_data: ESObject) => { countA++; });
      hub.on('event:b', (_data: ESObject) => { countB++; });
      hub.clearEvent('event:a');
      const emptyPayload: ESObject = {};
      hub.emit('event:a', emptyPayload);
      hub.emit('event:b', emptyPayload);
      expect(countA).assertEqual(0);
      expect(countB).assertEqual(1);
    });

    it('should_work_with_GatewayEvents_NOT_FOUND', 0, () => {
      resetHub();
      const hub: EventHub = EventHub.getInstance();
      let received: number = 0;
      hub.on(GatewayEvents.NOT_FOUND, (_data: ESObject) => {
        received++;
      });
      hub.emit(GatewayEvents.NOT_FOUND, {});
      expect(received).assertEqual(1);
    });

    it('should_work_with_GatewayEvents_DISCOVERED', 0, () => {
      resetHub();
      const hub: EventHub = EventHub.getInstance();
      let receivedHost: string = '';
      hub.on(GatewayEvents.DISCOVERED, (data: ESObject) => {
        const eventData = data as Record<string, ESObject>;
        receivedHost = eventData['host'] as string;
      });
      const payload: Record<string, ESObject> = {};
      payload['host'] = '192.168.1.100';
      payload['baseUrl'] = 'https://192.168.1.100:3443';
      payload['wssUrl'] = 'wss://192.168.1.100:3443/api/v1/ws';
      hub.emit(GatewayEvents.DISCOVERED, payload);
      expect(receivedHost).assertEqual('192.168.1.100');
    });

    it('should_support_multiple_events_independently', 0, () => {
      resetHub();
      const hub: EventHub = EventHub.getInstance();
      let deviceCount: number = 0;
      let gatewayCount: number = 0;
      hub.on(DeviceEvents.INITIAL_SYNC, (_data: ESObject) => { deviceCount++; });
      hub.on(GatewayEvents.NOT_FOUND, (_data: ESObject) => { gatewayCount++; });
      hub.emit(DeviceEvents.INITIAL_SYNC, {});
      hub.emit(GatewayEvents.NOT_FOUND, {});
      expect(deviceCount).assertEqual(1);
      expect(gatewayCount).assertEqual(1);
    });
  });
}
