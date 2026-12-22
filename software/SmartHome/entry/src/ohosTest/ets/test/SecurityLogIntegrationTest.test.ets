/**
 * SecurityEventBus 集成测试 (ohosTest)
 */
import { describe, it, expect, afterEach } from '@ohos/hypium';
import { SecurityEventBus, SecurityLogEntry, SecurityLogLevel } from 'common';

export default function securityLogIntegrationTest(): void {
  describe('SecurityLog_Integration', () => {

    // 每个用例结束后清理
    afterEach(() => {
      SecurityEventBus.destroy();
    });

    it('should_init_and_retrieve_instance', 0, () => {
      const bus: SecurityEventBus = SecurityEventBus.init();
      expect(bus !== null).assertTrue();

      const retrieved: SecurityEventBus | null = SecurityEventBus.getInstance();
      expect(retrieved === bus).assertTrue();
    });

    it('should_publish_and_receive_event', 0, () => {
      SecurityEventBus.init();
      const bus: SecurityEventBus = SecurityEventBus.init();

      const receivedTypes: string[] = [];
      const receivedMessages: string[] = [];
      bus.subscribe((entry: SecurityLogEntry) => {
        receivedTypes.push(entry.type);
        receivedMessages.push(entry.message);
      });

      const entry: SecurityLogEntry = {
        type: 'INTEGRATION_TEST',
        level: SecurityLogLevel.INFO,
        message: 'Integration test message',
        timestamp: Date.now(),
      };
      SecurityEventBus.publish(entry);

      expect(receivedTypes.length).assertEqual(1);
      expect(receivedTypes[0]).assertEqual('INTEGRATION_TEST');
      expect(receivedMessages[0]).assertEqual('Integration test message');
    });

    it('should_handle_multiple_subscribers', 0, () => {
      SecurityEventBus.init();
      const bus: SecurityEventBus = SecurityEventBus.init();

      let count: number = 0;
      const cb1: (entry: SecurityLogEntry) => void = (_entry: SecurityLogEntry) => { count++; };
      const cb2: (entry: SecurityLogEntry) => void = (_entry: SecurityLogEntry) => { count++; };

      bus.subscribe(cb1);
      bus.subscribe(cb2);

      const entry: SecurityLogEntry = {
        type: 'MULTI',
        level: SecurityLogLevel.WARN,
        message: 'Multi subscriber',
        timestamp: Date.now(),
      };
      SecurityEventBus.publish(entry);

      expect(count).assertEqual(2);
    });

    it('should_publish_silently_when_not_initialized', 0, () => {
      let threw: boolean = false;
      try {
        const entry: SecurityLogEntry = {
          type: 'NOOP',
          level: SecurityLogLevel.DEBUG,
          message: 'Should be silent',
          timestamp: Date.now(),
        };
        SecurityEventBus.publish(entry);
      } catch (_err) {
        threw = true;
      }
      expect(threw).assertFalse();
    });

    it('should_maintain_buffer_history', 0, () => {
      SecurityEventBus.init();
      const bus: SecurityEventBus = SecurityEventBus.init();

      const entry1: SecurityLogEntry = {
        type: 'HIST',
        level: SecurityLogLevel.INFO,
        message: 'First',
        timestamp: 1000,
      };
      const entry2: SecurityLogEntry = {
        type: 'HIST',
        level: SecurityLogLevel.ERROR,
        message: 'Second',
        timestamp: 2000,
      };

      SecurityEventBus.publish(entry1);
      SecurityEventBus.publish(entry2);

      const history: SecurityLogEntry[] = bus.getHistory();
      expect(history.length).assertEqual(2);
      // 最新在前
      expect(history[0].message).assertEqual('Second');
      expect(history[1].message).assertEqual('First');
    });

  });
}
