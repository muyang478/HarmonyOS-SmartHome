/**
 * TimeUtil 单元测试
 *
 * 验证时间格式化工具的核心功能:
 *   1. formatTime()  → 13 位毫秒时间戳 → HH:mm:ss
 *   2. formatDateTime() → 13 位毫秒时间戳 → yyyy-MM-dd HH:mm:ss
 *   3. formatRelative()  → 相对时间描述
 *   4. formatDuration()  → 持续时间格式化
 *   5. now() → 返回合理的时间戳
 */
import { describe, it, expect } from '@ohos/hypium';
import { TimeUtil } from 'common';

export default function TimeUtilTest(): void {
  describe('TimeUtil', () => {

    it('should_format_time_as_HH_mm_ss', 0, () => {
      // 14:30:05 UTC
      const ts = new Date('2026-07-12T14:30:05Z').getTime();
      const result = TimeUtil.formatTime(ts);
      // HH:mm:ss 格式
      expect(result.length).assertEqual(8);
      expect(result.includes(':')).assertTrue();
    });

    it('should_format_date_time_correctly', 0, () => {
      const ts = new Date('2026-07-12T14:30:05Z').getTime();
      const result = TimeUtil.formatDateTime(ts);
      expect(result.startsWith('2026')).assertTrue();
      expect(result.length).assertEqual(19);
    });

    it('should_format_ISO_correctly', 0, () => {
      const ts = new Date('2026-07-12T14:30:05Z').getTime();
      const result = TimeUtil.formatISO(ts);
      expect(result.includes('T')).assertTrue();
      expect(result.endsWith('Z')).assertTrue();
    });

    it('should_return_just_now_for_recent_timestamp', 0, () => {
      const recent = Date.now() - 30_000; // 30 秒前
      const result = TimeUtil.formatRelative(recent);
      expect(result).assertEqual('刚刚');
    });

    it('should_return_minutes_ago', 0, () => {
      const past = Date.now() - 5 * 60_000; // 5 分钟前
      const result = TimeUtil.formatRelative(past);
      expect(result.includes('分钟前')).assertTrue();
    });

    it('should_return_hours_ago', 0, () => {
      const past = Date.now() - 3 * 3_600_000; // 3 小时前
      const result = TimeUtil.formatRelative(past);
      expect(result.includes('小时前')).assertTrue();
    });

    it('should_return_days_ago', 0, () => {
      const past = Date.now() - 2 * 86_400_000; // 2 天前
      const result = TimeUtil.formatRelative(past);
      expect(result.includes('天前')).assertTrue();
    });

    it('should_format_duration_ms', 0, () => {
      const result = TimeUtil.formatDuration(320);
      expect(result).assertEqual('320ms');
    });

    it('should_format_duration_seconds', 0, () => {
      const result = TimeUtil.formatDuration(1500);
      expect(result).assertEqual('1.5s');
    });

    it('should_format_duration_minutes', 0, () => {
      const result = TimeUtil.formatDuration(125_000);
      expect(result.includes('m')).assertTrue();
      expect(result.includes('s')).assertTrue();
    });

    it('should_return_reasonable_now', 0, () => {
      const now = TimeUtil.now();
      // 应该在 2025~2027 年之间
      expect(now > 1_700_000_000_000).assertTrue();
      expect(now < 2_000_000_000_000).assertTrue();
    });

    it('should_handle_zero_timestamp', 0, () => {
      const result = TimeUtil.formatTime(0);
      expect(result.length).assertEqual(8);
    });

    it('should_format_full_date_for_old_timestamp', 0, () => {
      const past = Date.now() - 14 * 86_400_000; // 14 天前
      const result = TimeUtil.formatRelative(past);
      // 超过一周应显示完整日期
      expect(result.includes('-')).assertTrue();
      expect(result.length).assertLarger(10);
    });
  });
}
