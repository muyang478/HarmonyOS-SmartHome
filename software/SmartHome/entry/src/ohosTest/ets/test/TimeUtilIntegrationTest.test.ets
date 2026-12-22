/**
 * TimeUtil 集成测试
 *
 * 验证时间格式化工具类的全链路功能:
 *   1. formatTime → HH:mm:ss 格式
 *   2. formatDateTime → yyyy-MM-dd HH:mm:ss 格式
 *   3. formatISO → ISO 8601 格式
 *   4. formatRelative → 相对时间描述（刚刚/分钟前/小时前/天前）
 *   5. formatDuration → 持续时间格式化（ms/s/m）
 *   6. now() → 返回合理的时间戳
 *
 * 运行方式: DevEco Studio → 右键 entry → Run 'OhosTest'
 */
import { describe, it, expect } from '@ohos/hypium';
import { TimeUtil } from 'common';

export default function timeUtilIntegrationTest(): void {
  describe('TimeUtil_Integration', () => {

    // ---- formatTime ----

    it('formatTime_应返回HH_mm_ss格式', 0, () => {
      // 使用已知时间戳: 2025-01-02T14:30:05.000Z
      const ts: number = new Date('2025-01-02T14:30:05').getTime();
      const result: string = TimeUtil.formatTime(ts);
      expect(result.length).assertEqual(8);
      expect(result).assertContain(':');
    });

    it('formatTime_应有两位数字的小时分钟秒', 0, () => {
      // 2025-01-02T03:04:05
      const ts: number = new Date('2025-01-02T03:04:05').getTime();
      const result: string = TimeUtil.formatTime(ts);
      // 格式应包含零填充
      const parts: string[] = result.split(':');
      expect(parts.length).assertEqual(3);
      for (let i: number = 0; i < parts.length; i++) {
        expect(parts[i].length).assertEqual(2);
      }
    });

    // ---- formatDateTime ----

    it('formatDateTime_应返回yyyy_MM_dd_HH_mm_ss格式', 0, () => {
      const ts: number = new Date('2025-01-02T14:30:05').getTime();
      const result: string = TimeUtil.formatDateTime(ts);
      expect(result.length).assertEqual(19);
      expect(result).assertContain('-');
      expect(result).assertContain(':');
      expect(result).assertContain(' ');
    });

    // ---- formatISO ----

    it('formatISO_应返回ISO8601格式', 0, () => {
      const ts: number = new Date('2025-01-02T14:30:05.000Z').getTime();
      const result: string = TimeUtil.formatISO(ts);
      expect(result).assertContain('T');
      expect(result).assertContain('Z');
      expect(result.length).assertEqual(24);
    });

    // ---- formatRelative ----

    it('formatRelative_刚刚', 0, () => {
      const recent: number = Date.now() - 5000;
      const result: string = TimeUtil.formatRelative(recent);
      expect(result).assertEqual('刚刚');
    });

    it('formatRelative_分钟前', 0, () => {
      const ago: number = Date.now() - 3 * 60 * 1000;
      const result: string = TimeUtil.formatRelative(ago);
      expect(result).assertContain('分钟前');
    });

    it('formatRelative_小时前', 0, () => {
      const ago: number = Date.now() - 2 * 3600 * 1000;
      const result: string = TimeUtil.formatRelative(ago);
      expect(result).assertContain('小时前');
    });

    it('formatRelative_天前', 0, () => {
      const ago: number = Date.now() - 3 * 86400 * 1000;
      const result: string = TimeUtil.formatRelative(ago);
      expect(result).assertContain('天前');
    });

    it('formatRelative_超过一周应回退到日期格式', 0, () => {
      const ago: number = Date.now() - 10 * 86400 * 1000;
      const result: string = TimeUtil.formatRelative(ago);
      expect(result).assertContain('-');
    });

    // ---- formatDuration ----

    it('formatDuration_毫秒级', 0, () => {
      const result: string = TimeUtil.formatDuration(500);
      expect(result).assertContain('ms');
    });

    it('formatDuration_秒级', 0, () => {
      const result: string = TimeUtil.formatDuration(3500);
      expect(result).assertContain('s');
    });

    it('formatDuration_分钟级', 0, () => {
      const result: string = TimeUtil.formatDuration(125000);
      expect(result).assertContain('m');
      expect(result).assertContain('s');
    });

    // ---- now() ----

    it('now_应返回接近当前时间的13位时间戳', 0, () => {
      const before: number = Date.now();
      const ts: number = TimeUtil.now();
      const after: number = Date.now();
      expect(ts >= before).assertTrue();
      expect(ts <= after).assertTrue();
      expect(ts > 1700000000000).assertTrue();
    });

  });
}
