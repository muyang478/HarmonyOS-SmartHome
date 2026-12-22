// ============================================================
// common/utils/TimeUtil.ets
// 时间格式化工具
//

//
// 提供统一的时间格式化函数:
//   - 13 位毫秒时间戳 → 可读字符串
//   - ISO 8601 格式化
//   - 相对时间描述（刚刚/X 分钟前）
// ============================================================

export class TimeUtil {

  /**
   * 格式化 13 位毫秒时间戳为 HH:mm:ss
   *
   * @param timestampMs 13 位毫秒时间戳
   * @returns 格式化后的时间字符串，如 "14:30:05"
   */
  static formatTime(timestampMs: number): string {
    const date = new Date(timestampMs);
    const hh = String(date.getHours()).padStart(2, '0');
    const mm = String(date.getMinutes()).padStart(2, '0');
    const ss = String(date.getSeconds()).padStart(2, '0');
    return `${hh}:${mm}:${ss}`;
  }

  /**
   * 格式化 13 位毫秒时间戳为 yyyy-MM-dd HH:mm:ss
   *
   * @param timestampMs 13 位毫秒时间戳
   * @returns 完整日期时间字符串
   */
  static formatDateTime(timestampMs: number): string {
    const date = new Date(timestampMs);
    const y = date.getFullYear();
    const M = String(date.getMonth() + 1).padStart(2, '0');
    const d = String(date.getDate()).padStart(2, '0');
    const hh = String(date.getHours()).padStart(2, '0');
    const mm = String(date.getMinutes()).padStart(2, '0');
    const ss = String(date.getSeconds()).padStart(2, '0');
    return `${y}-${M}-${d} ${hh}:${mm}:${ss}`;
  }

  /**
   * 格式化 13 位毫秒时间戳为 ISO 8601 字符串
   *
   * @param timestampMs 13 位毫秒时间戳
   * @returns ISO 8601 字符串，如 "2026-07-12T14:30:05.000Z"
   */
  static formatISO(timestampMs: number): string {
    return new Date(timestampMs).toISOString();
  }

  /**
   * 获取相对时间描述
   *
   * @param timestampMs 13 位毫秒时间戳（过去的时间）
   * @returns 相对时间描述，如 "刚刚"、"3 分钟前"、"2 小时前"
   */
  static formatRelative(timestampMs: number): string {
    const now = Date.now();
    const diff = now - timestampMs;

    if (diff < 0) {
      return '未来';
    }
    if (diff < 60_000) {
      return '刚刚';
    }
    if (diff < 3_600_000) {
      const minutes = Math.floor(diff / 60_000);
      return `${minutes} 分钟前`;
    }
    if (diff < 86_400_000) {
      const hours = Math.floor(diff / 3_600_000);
      return `${hours} 小时前`;
    }
    if (diff < 604_800_000) {
      const days = Math.floor(diff / 86_400_000);
      return `${days} 天前`;
    }

    // 超过一周，直接显示日期
    return TimeUtil.formatDateTime(timestampMs);
  }

  /**
   * 格式化持续时间（毫秒 → 可读字符串）
   *
   * @param durationMs 持续时间（毫秒）
   * @returns 可读的持续时间，如 "1.5s"、"320ms"
   */
  static formatDuration(durationMs: number): string {
    if (durationMs < 1000) {
      return `${durationMs}ms`;
    }
    if (durationMs < 60_000) {
      return `${(durationMs / 1000).toFixed(1)}s`;
    }
    const minutes = Math.floor(durationMs / 60_000);
    const seconds = Math.floor((durationMs % 60_000) / 1000);
    return `${minutes}m ${seconds}s`;
  }

  /**
   * 获取当前 13 位毫秒时间戳
   *
   * @returns 当前时间的毫秒时间戳
   */
  static now(): number {
    return Date.now();
  }
}
