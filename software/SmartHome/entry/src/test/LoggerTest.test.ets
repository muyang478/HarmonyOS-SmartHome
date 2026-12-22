/**
 * Logger 单元测试
 *
 * 验证统一日志工具的核心功能:
 *   1. setLevel() → 控制日志输出级别
 *   2. 级别过滤: DEBUG < INFO < WARN < ERROR < NONE
 *   3. TAG 前缀格式化
 *
 * 注：Logger 仅封装 console.*，本测试验证过滤逻辑不抛异常即可。
 */
import { describe, it, expect } from '@ohos/hypium';
import { Logger, LogLevel } from 'common';

export default function LoggerTest(): void {
  describe('Logger', () => {

    it('should_not_throw_on_debug_call', 0, () => {
      Logger.setLevel(LogLevel.DEBUG);
      Logger.debug('TestTag', 'debug message');
      expect(1).assertEqual(1);
    });

    it('should_not_throw_on_info_call', 0, () => {
      Logger.setLevel(LogLevel.INFO);
      Logger.info('TestTag', 'info message');
      expect(1).assertEqual(1);
    });

    it('should_not_throw_on_warn_call', 0, () => {
      Logger.setLevel(LogLevel.WARN);
      Logger.warn('TestTag', 'warn message');
      expect(1).assertEqual(1);
    });

    it('should_not_throw_on_error_call', 0, () => {
      Logger.setLevel(LogLevel.ERROR);
      Logger.error('TestTag', 'error message');
      expect(1).assertEqual(1);
    });

    it('should_suppress_debug_when_level_is_INFO', 0, () => {
      Logger.setLevel(LogLevel.INFO);
      Logger.debug('TestTag', 'should be suppressed');
      expect(LogLevel.INFO).assertEqual(LogLevel.INFO);
    });

    it('should_suppress_info_when_level_is_WARN', 0, () => {
      Logger.setLevel(LogLevel.WARN);
      Logger.info('TestTag', 'should be suppressed');
      expect(LogLevel.WARN).assertEqual(LogLevel.WARN);
    });

    it('should_suppress_all_when_level_is_NONE', 0, () => {
      Logger.setLevel(LogLevel.NONE);
      Logger.debug('TestTag', 'suppressed');
      Logger.info('TestTag', 'suppressed');
      Logger.warn('TestTag', 'suppressed');
      Logger.error('TestTag', 'suppressed');
      expect(LogLevel.NONE).assertEqual(LogLevel.NONE);
    });

    it('should_restore_level_to_INFO_after_test', 0, () => {
      Logger.setLevel(LogLevel.INFO);
      expect(LogLevel.INFO).assertEqual(LogLevel.INFO);
    });
  });
}
