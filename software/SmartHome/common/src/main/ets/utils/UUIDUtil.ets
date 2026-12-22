// ============================================================
// common/utils/UUIDUtil.ets
// UUID 与消息 ID 生成工具
//

//
// 用于:
//   - 生成配网 Token (一次性凭证)
//   - 生成消息 msg_id (消息关联)
//   - 生成设备注册 ID
// ============================================================

export class UUIDUtil {

  /** 字符集：小写字母 + 数字 */
  private static readonly CHARSET: string = 'abcdefghijklmnopqrstuvwxyz0123456789';

  /**
   * 生成 UUID v4 格式的唯一标识符
   *
   * @returns UUID 字符串，如 "a3f2b1c4-5d6e-7f8a-9b0c-1d2e3f4a5b6c"
   */
  static generate(): string {
    const hex = '0123456789abcdef';
    const template = 'xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx';
    let uuid = '';

    for (let i = 0; i < template.length; i++) {
      const c = template.charAt(i);
      if (c === 'x') {
        uuid += hex.charAt(Math.floor(Math.random() * 16));
      } else if (c === 'y') {
        // y = 8/9/a/b
        uuid += hex.charAt(Math.floor(Math.random() * 4) + 8);
      } else {
        uuid += c;
      }
    }

    return uuid;
  }

  /**
   * 生成短 ID（用于设备 ID 后缀等场景）
   *
   * @param length 生成字符串的长度（默认 6）
   * @returns 随机字符串，如 "a3f2b1"
   */
  static short(length: number = 6): string {
    let result = '';
    for (let i = 0; i < length; i++) {
      result += UUIDUtil.CHARSET.charAt(Math.floor(Math.random() * UUIDUtil.CHARSET.length));
    }
    return result;
  }

  /**
   * 生成消息 ID（带时间戳前缀的短 ID）
   *
   * 用于 HTTP/WSS 消息的 msg_id 字段，用于关联消息。
   *
   * @returns 消息 ID，如 "msg_1701234567_a3f2b1"
   */
  static generateMsgId(): string {
    const ts = Math.floor(Date.now() / 1000); // 秒级时间戳
    const rand = UUIDUtil.short(6);
    return `msg_${ts}_${rand}`;
  }

  /**
   * 生成配网 Token（一次性凭证）
   *
   * 用于 BLE 配网时向 ESP32 证明配网请求的合法性。
   *
   * @returns 32 字符的随机 Token 字符串
   */
  static generateToken(): string {
    let token = '';
    for (let i = 0; i < 32; i++) {
      token += UUIDUtil.CHARSET[Math.floor(Math.random() * UUIDUtil.CHARSET.length)];
    }
    return token;
  }

  /**
   * 生成设备注册 ID
   *
   * 格式: {deviceType}_{random}，如 "light_a2b"
   *
   * @param deviceType 设备类型标识，如 "light"
   * @returns 设备注册 ID
   */
  static generateDeviceId(deviceType: string): string {
    const rand = UUIDUtil.short(3);
    return `${deviceType}_${rand}`;
  }
}
