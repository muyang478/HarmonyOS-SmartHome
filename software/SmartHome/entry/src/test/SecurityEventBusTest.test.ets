/**
 * SecurityEventBus 本地单元测试
 */
import { describe, it, expect, afterEach } from '@ohos/hypium';
import { SecurityEventBus, SecurityLogEntry, SecurityLogLevel } from 'common';

export default function securityEventBusTest(): void {
  describe('SecurityEventBus', () => {

    // 每个用例结束后清理
    afterEach(() => {
      SecurityEventBus.destroy();
    });

    it('初始状态_instance应为null', 0, () => {
      const bus: SecurityEventBus | null = SecurityEventBus.getInstance();
      expect(bus === null).assertTrue();
    });

    it('init_应创建实例', 0, () => {
      const bus: SecurityEventBus = SecurityEventBus.init();
      expect(bus !== null).assertTrue();

      const same: SecurityEventBus | null = SecurityEventBus.getInstance();
      expect(same === bus).assertTrue();
    });

    it('publish_未初始化时不应抛异常', 0, () => {
      // 确保未初始化
      SecurityEventBus.destroy();

      let threw: boolean = false;
      try {
        const entry: SecurityLogEntry = {
          type: 'TEST',
          level: SecurityLogLevel.INFO,
          message: 'test message',
          timestamp: Date.now(),
        };
        SecurityEventBus.publish(entry);
      } catch (_err) {
        threw = true;
      }
      expect(threw).assertFalse();
    });

    it('publish_应有订阅者接收到事件', 0, () => {
      SecurityEventBus.init();

      const receivedTypes: string[] = [];
      const receivedLevels: SecurityLogLevel[] = [];
      const receivedMessages: string[] = [];
      const receivedTimestamps: number[] = [];
      const callback: (entry: SecurityLogEntry) => void = (entry: SecurityLogEntry) => {
        receivedTypes.push(entry.type);
        receivedLevels.push(entry.level);
        receivedMessages.push(entry.message);
        receivedTimestamps.push(entry.timestamp);
      };

      const bus: SecurityEventBus = SecurityEventBus.init();
      bus.subscribe(callback);

      const entry: SecurityLogEntry = {
        type: 'TEST',
        level: SecurityLogLevel.WARN,
        message: 'warning message',
        timestamp: 1234567890,
      };
      SecurityEventBus.publish(entry);

      expect(receivedTypes.length).assertEqual(1);
      expect(receivedTypes[0]).assertEqual('TEST');
      expect(receivedLevels[0]).assertEqual(SecurityLogLevel.WARN);
      expect(receivedMessages[0]).assertEqual('warning message');
      expect(receivedTimestamps[0]).assertEqual(1234567890);
    });

    it('getHistory_应返回缓冲区副本', 0, () => {
      SecurityEventBus.init();

      const entry: SecurityLogEntry = {
        type: 'TEST',
        level: SecurityLogLevel.INFO,
        message: 'msg',
        timestamp: Date.now(),
      };
      SecurityEventBus.publish(entry);

      const bus: SecurityEventBus = SecurityEventBus.init();
      const history: SecurityLogEntry[] = bus.getHistory();
      expect(history.length).assertEqual(1);
      expect(history[0].type).assertEqual('TEST');
    });

    it('缓冲区不应超过100条上限', 0, () => {
      SecurityEventBus.init();
      const bus: SecurityEventBus = SecurityEventBus.init();

      // 发布 150 条
      for (let i: number = 0; i < 150; i++) {
        const entry: SecurityLogEntry = {
          type: 'BULK',
          level: SecurityLogLevel.DEBUG,
          message: `msg_${i}`,
          timestamp: Date.now(),
        };
        SecurityEventBus.publish(entry);
      }

      expect(bus.getBufferSize()).assertEqual(100);
    });

    it('setEnabled_false_应阻止事件分发', 0, () => {
      SecurityEventBus.init();
      const bus: SecurityEventBus = SecurityEventBus.init();

      let received: boolean = false;
      bus.subscribe((_entry: SecurityLogEntry) => {
        received = true;
      });

      bus.setEnabled(false);

      const entry: SecurityLogEntry = {
        type: 'TEST',
        level: SecurityLogLevel.INFO,
        message: 'should be silenced',
        timestamp: Date.now(),
      };
      SecurityEventBus.publish(entry);

      expect(received).assertFalse();
    });

    it('unsubscribe_应取消订阅', 0, () => {
      SecurityEventBus.init();
      const bus: SecurityEventBus = SecurityEventBus.init();

      let callCount: number = 0;
      const callback: (entry: SecurityLogEntry) => void = (_entry: SecurityLogEntry) => {
        callCount++;
      };

      bus.subscribe(callback);

      const entry1: SecurityLogEntry = {
        type: 'TEST',
        level: SecurityLogLevel.INFO,
        message: 'first',
        timestamp: Date.now(),
      };
      SecurityEventBus.publish(entry1);
      expect(callCount).assertEqual(1);

      bus.unsubscribe(callback);

      const entry2: SecurityLogEntry = {
        type: 'TEST',
        level: SecurityLogLevel.INFO,
        message: 'second',
        timestamp: Date.now(),
      };
      SecurityEventBus.publish(entry2);
      expect(callCount).assertEqual(1); // 不应再增加
    });

    it('clearBuffer_应清空所有日志', 0, () => {
      SecurityEventBus.init();
      const bus: SecurityEventBus = SecurityEventBus.init();

      const entry: SecurityLogEntry = {
        type: 'TEST',
        level: SecurityLogLevel.INFO,
        message: 'msg',
        timestamp: Date.now(),
      };
      SecurityEventBus.publish(entry);

      expect(bus.getBufferSize()).assertEqual(1);

      bus.clearBuffer();
      expect(bus.getBufferSize()).assertEqual(0);
    });

    it('getSubscriberCount_应返回订阅者数量', 0, () => {
      SecurityEventBus.init();
      const bus: SecurityEventBus = SecurityEventBus.init();

      expect(bus.getSubscriberCount()).assertEqual(0);

      const cb1: (entry: SecurityLogEntry) => void = (_entry: SecurityLogEntry) => {};
      const cb2: (entry: SecurityLogEntry) => void = (_entry: SecurityLogEntry) => {};
      bus.subscribe(cb1);
      bus.subscribe(cb2);

      expect(bus.getSubscriberCount()).assertEqual(2);
    });

  });
}
