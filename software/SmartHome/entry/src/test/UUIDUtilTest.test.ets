/**
 * UUIDUtil 单元测试
 *
 * 验证 UUID / 消息 ID 生成工具的核心功能:
 *   1. generate()     → UUID v4 格式
 *   2. short()        → 指定长度的随机字符串
 *   3. generateMsgId() → msg_ 前缀 + 时间戳 + 随机后缀
 *   4. generateToken() → 32 字符随机 Token
 *   5. generateDeviceId() → {type}_{random}
 */
import { describe, it, expect } from '@ohos/hypium';
import { UUIDUtil } from 'common';

export default function UUIDUtilTest(): void {
  describe('UUIDUtil', () => {

    it('should_generate_valid_UUID_format', 0, () => {
      const uuid = UUIDUtil.generate();
      // UUID v4 格式: xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx
      expect(uuid.length).assertEqual(36);
      // 包含 5 个破折号
      const dashCount = uuid.split('-').length - 1;
      expect(dashCount).assertEqual(4);
    });

    it('should_generate_unique_UUIDs', 0, () => {
      const uuids: string[] = [];
      for (let i = 0; i < 50; i++) {
        uuids.push(UUIDUtil.generate());
      }
      // 50 次生成，不应有重复
      const unique = new Set(uuids);
      expect(unique.size).assertEqual(50);
    });

    it('should_generate_short_string_with_default_length', 0, () => {
      const result = UUIDUtil.short();
      expect(result.length).assertEqual(6);
    });

    it('should_generate_short_string_with_custom_length', 0, () => {
      const result = UUIDUtil.short(10);
      expect(result.length).assertEqual(10);
    });

    it('should_generate_short_string_with_alphanumeric_only', 0, () => {
      const result = UUIDUtil.short(20);
      const alphanumeric = /^[a-z0-9]+$/;
      expect(alphanumeric.test(result)).assertTrue();
    });

    it('should_generate_msg_id_with_correct_format', 0, () => {
      const msgId = UUIDUtil.generateMsgId();
      // 格式: msg_{timestamp}_{6-chars}
      expect(msgId.startsWith('msg_')).assertTrue();
      const parts = msgId.split('_');
      expect(parts.length).assertEqual(3);
    });

    it('should_generate_unique_msg_ids', 0, () => {
      const ids: string[] = [];
      for (let i = 0; i < 20; i++) {
        ids.push(UUIDUtil.generateMsgId());
      }
      const unique = new Set(ids);
      expect(unique.size).assertEqual(20);
    });

    it('should_generate_token_with_32_chars', 0, () => {
      const token = UUIDUtil.generateToken();
      expect(token.length).assertEqual(32);
    });

    it('should_generate_unique_tokens', 0, () => {
      const tokens: string[] = [];
      for (let i = 0; i < 30; i++) {
        tokens.push(UUIDUtil.generateToken());
      }
      const unique = new Set(tokens);
      expect(unique.size).assertEqual(30);
    });

    it('should_generate_token_with_alphanumeric_only', 0, () => {
      const token = UUIDUtil.generateToken();
      const alphanumeric = /^[a-z0-9]+$/;
      expect(alphanumeric.test(token)).assertTrue();
    });

    it('should_generate_device_id_with_correct_format', 0, () => {
      const deviceId = UUIDUtil.generateDeviceId('light');
      expect(deviceId.startsWith('light_')).assertTrue();
      // 格式: light_xxx（3 位随机后缀）
      expect(deviceId.length).assertEqual(9);
    });

    it('should_generate_device_id_with_varied_types', 0, () => {
      const types = ['light', 'door', 'air_conditioner', 'temp_humidity'];
      for (const type of types) {
        const deviceId = UUIDUtil.generateDeviceId(type);
        expect(deviceId.startsWith(`${type}_`)).assertTrue();
      }
    });
  });
}
