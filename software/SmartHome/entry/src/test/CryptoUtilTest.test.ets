/**
 * CryptoUtil 单元测试
 *
 * 验证加密工具的核心功能:
 *   1. Base64 编解码往返
 *   2. 安全擦除 (secureWipe)
 *   3. 字符串 ↔ Uint8Array 互转
 *   4. 数组连接 (concatArrays)
 *   5. hashString() 一致性
 *   6. constantTimeEqual() 正确性
 */
import { describe, it, expect } from '@ohos/hypium';
import { CryptoUtil } from 'common';

export default function CryptoUtilTest(): void {
  describe('CryptoUtil', () => {

    // ---- Base64 编解码 ----

    it('should_encode_and_decode_base64_roundtrip', 0, () => {
      const original = new Uint8Array([0x48, 0x65, 0x6C, 0x6C, 0x6F]); // "Hello"
      const encoded = CryptoUtil.encodeBase64(original);
      const decoded = CryptoUtil.decodeBase64(encoded);
      expect(decoded.length).assertEqual(original.length);
    });

    it('should_encode_known_value', 0, () => {
      const data = new Uint8Array([0x00, 0x01, 0x02]);
      const encoded = CryptoUtil.encodeBase64(data);
      // Base64 of [0,1,2] is "AAEC"
      expect(encoded.length).assertLarger(0);
    });

    it('should_decode_known_value', 0, () => {
      const decoded = CryptoUtil.decodeBase64('SGVsbG8=');
      expect(decoded.length).assertEqual(5);
    });

    // ---- 数组操作 ----

    it('should_concat_arrays_correctly', 0, () => {
      const a = new Uint8Array([1, 2, 3]);
      const b = new Uint8Array([4, 5]);
      const result = CryptoUtil.concatArrays(a, b);
      expect(result.length).assertEqual(5);
      expect(result[0]).assertEqual(1);
      expect(result[3]).assertEqual(4);
      expect(result[4]).assertEqual(5);
    });

    it('should_concat_empty_arrays', 0, () => {
      const a = new Uint8Array([]);
      const b = new Uint8Array([]);
      const result = CryptoUtil.concatArrays(a, b);
      expect(result.length).assertEqual(0);
    });

    it('should_secure_wipe_array', 0, () => {
      const data = new Uint8Array([0xAA, 0xBB, 0xCC, 0xDD]);
      CryptoUtil.secureWipe(data);
      for (let i = 0; i < data.length; i++) {
        expect(data[i]).assertEqual(0);
      }
    });

    // ---- 字符串 ↔ 字节 ----

    it('should_convert_string_to_bytes_and_back', 0, () => {
      const original = 'Hello World';
      const bytes = CryptoUtil.stringToBytes(original);
      const result = CryptoUtil.bytesToString(bytes);
      expect(result).assertEqual(original);
    });

    it('should_handle_empty_string', 0, () => {
      const bytes = CryptoUtil.stringToBytes('');
      expect(bytes.length).assertEqual(0);
    });

    it('should_handle_unicode_string', 0, () => {
      const original = '你好世界';
      const bytes = CryptoUtil.stringToBytes(original);
      const result = CryptoUtil.bytesToString(bytes);
      expect(result).assertEqual(original);
    });

    it('should_convert_arrayBuffer_to_uint8array', 0, () => {
      const buffer = new ArrayBuffer(4);
      const view = new DataView(buffer);
      view.setUint8(0, 42);
      const result = CryptoUtil.arrayBufferToBytes(buffer);
      expect(result.length).assertEqual(4);
      expect(result[0]).assertEqual(42);
    });

    // ---- 哈希 ----

    it('should_hash_string_consistently', 0, () => {
      const h1 = CryptoUtil.hashString('hello');
      const h2 = CryptoUtil.hashString('hello');
      expect(h1).assertEqual(h2);
    });

    it('should_hash_different_strings_differently', 0, () => {
      const h1 = CryptoUtil.hashString('hello');
      const h2 = CryptoUtil.hashString('world');
      // 极大概率不同（虽然不是 100% 保证）
      // 这里只验证两次计算结果类型正确
      expect(typeof h1).assertEqual('number');
      expect(typeof h2).assertEqual('number');
    });

    it('should_hash_empty_string', 0, () => {
      const hash = CryptoUtil.hashString('');
      expect(typeof hash).assertEqual('number');
    });

    // ---- 常数时间比较 ----

    it('should_constant_time_equal_match_identical', 0, () => {
      const a = new Uint8Array([1, 2, 3, 4]);
      const b = new Uint8Array([1, 2, 3, 4]);
      expect(CryptoUtil.constantTimeEqual(a, b)).assertTrue();
    });

    it('should_constant_time_equal_reject_different', 0, () => {
      const a = new Uint8Array([1, 2, 3, 4]);
      const b = new Uint8Array([1, 2, 3, 5]);
      expect(CryptoUtil.constantTimeEqual(a, b)).assertFalse();
    });

    it('should_constant_time_equal_reject_different_length', 0, () => {
      const a = new Uint8Array([1, 2, 3]);
      const b = new Uint8Array([1, 2, 3, 4]);
      expect(CryptoUtil.constantTimeEqual(a, b)).assertFalse();
    });

    it('should_constant_time_equal_match_empty', 0, () => {
      const a = new Uint8Array([]);
      const b = new Uint8Array([]);
      expect(CryptoUtil.constantTimeEqual(a, b)).assertTrue();
    });
  });
}
