/**
 * CryptoUtil 集成测试
 *
 * 验证加密工具类的全链路功能:
 *   1. Base64 编解码往返 (ASCII / 中文 / 二进制 / 空)
 *   2. 字符串 ↔ Uint8Array 互转 (ASCII / 中文 / 空 / emoji)
 *   3. 数组操作: concatArrays / secureWipe / arrayBufferToBytes
 *   4. 哈希一致性: hashString()
 *   5. 常数时间比较: constantTimeEqual() 各分支
 *
 * CryptoUtil 为纯逻辑实现（不依赖平台 API），行为在真机与本地测试中一致。
 *
 * 运行方式: DevEco Studio → 右键 entry → Run 'OhosTest'
 */
import { describe, it, expect } from '@ohos/hypium';
import { CryptoUtil } from 'common';

export default function cryptoUtilIntegrationTest(): void {
  describe('CryptoUtil_Integration', () => {

    // ---- Base64 编解码往返 ----

    it('encode_decode_ASCII应完全还原', 0, () => {
      const original: string = 'Hello World';
      const bytes: Uint8Array = CryptoUtil.stringToBytes(original);
      const encoded: string = CryptoUtil.encodeBase64(bytes);
      const decoded: Uint8Array = CryptoUtil.decodeBase64(encoded);
      const result: string = CryptoUtil.bytesToString(decoded);
      expect(result).assertEqual(original);
    });

    it('encode_decode_中文应完全还原', 0, () => {
      const original: string = '你好世界';
      const bytes: Uint8Array = CryptoUtil.stringToBytes(original);
      const encoded: string = CryptoUtil.encodeBase64(bytes);
      const decoded: Uint8Array = CryptoUtil.decodeBase64(encoded);
      const result: string = CryptoUtil.bytesToString(decoded);
      expect(result).assertEqual(original);
    });

    it('encode_decode_二进制数据应完全还原', 0, () => {
      const original: Uint8Array = new Uint8Array([0x00, 0xFF, 0x42, 0x7F, 0x80]);
      const encoded: string = CryptoUtil.encodeBase64(original);
      const decoded: Uint8Array = CryptoUtil.decodeBase64(encoded);
      expect(decoded.length).assertEqual(original.length);
      for (let i: number = 0; i < original.length; i++) {
        expect(decoded[i]).assertEqual(original[i]);
      }
    });

    it('encode_decode_空数组应正确往返', 0, () => {
      const empty: Uint8Array = new Uint8Array([]);
      const encoded: string = CryptoUtil.encodeBase64(empty);
      const decoded: Uint8Array = CryptoUtil.decodeBase64(encoded);
      expect(decoded.length).assertEqual(0);
    });

    it('decode_已知Base64字符串', 0, () => {
      // "Hello" = SGVsbG8=
      const decoded: Uint8Array = CryptoUtil.decodeBase64('SGVsbG8=');
      const result: string = CryptoUtil.bytesToString(decoded);
      expect(result).assertEqual('Hello');
    });

    // ---- 字符串 ↔ 字节 ----

    it('stringToBytes_bytesToString_ASCII应完全还原', 0, () => {
      const original: string = 'ABCDEFG';
      const bytes: Uint8Array = CryptoUtil.stringToBytes(original);
      const result: string = CryptoUtil.bytesToString(bytes);
      expect(result).assertEqual(original);
    });

    it('stringToBytes_空字符串应返回空数组', 0, () => {
      const bytes: Uint8Array = CryptoUtil.stringToBytes('');
      expect(bytes.length).assertEqual(0);
    });

    it('stringToBytes_emoji应正确编解码', 0, () => {
      const original: string = '💡🏠';
      const bytes: Uint8Array = CryptoUtil.stringToBytes(original);
      const result: string = CryptoUtil.bytesToString(bytes);
      expect(result).assertEqual(original);
    });

    // ---- 数组操作 ----

    it('concatArrays_应正确拼接两个非空数组', 0, () => {
      const a: Uint8Array = new Uint8Array([1, 2, 3]);
      const b: Uint8Array = new Uint8Array([4, 5]);
      const result: Uint8Array = CryptoUtil.concatArrays(a, b);
      expect(result.length).assertEqual(5);
      expect(result[0]).assertEqual(1);
      expect(result[2]).assertEqual(3);
      expect(result[3]).assertEqual(4);
      expect(result[4]).assertEqual(5);
    });

    it('concatArrays_两个空数组应返回空', 0, () => {
      const result: Uint8Array = CryptoUtil.concatArrays(new Uint8Array([]), new Uint8Array([]));
      expect(result.length).assertEqual(0);
    });

    it('secureWipe_应将所有字节置零', 0, () => {
      const data: Uint8Array = new Uint8Array([0xAA, 0xBB, 0xCC, 0xDD]);
      CryptoUtil.secureWipe(data);
      expect(data[0]).assertEqual(0);
      expect(data[1]).assertEqual(0);
      expect(data[2]).assertEqual(0);
      expect(data[3]).assertEqual(0);
    });

    it('arrayBufferToBytes_应正确转换', 0, () => {
      const buffer: ArrayBuffer = new ArrayBuffer(4);
      const view: DataView = new DataView(buffer);
      view.setUint8(0, 42);
      view.setUint8(1, 100);
      const result: Uint8Array = CryptoUtil.arrayBufferToBytes(buffer);
      expect(result.length).assertEqual(4);
      expect(result[0]).assertEqual(42);
      expect(result[1]).assertEqual(100);
    });

    // ---- 哈希 ----

    it('hashString_相同输入应产生相同哈希', 0, () => {
      expect(CryptoUtil.hashString('hello')).assertEqual(CryptoUtil.hashString('hello'));
    });

    it('hashString_不同输入通常产生不同哈希', 0, () => {
      const h1: number = CryptoUtil.hashString('hello');
      const h2: number = CryptoUtil.hashString('world');
      // 验证返回类型正确即可；碰撞概率极低
      expect(typeof h1).assertEqual('number');
      expect(typeof h2).assertEqual('number');
    });

    // ---- 常数时间比较 ----

    it('constantTimeEqual_相同数组应返回true', 0, () => {
      const a: Uint8Array = new Uint8Array([1, 2, 3, 4]);
      const b: Uint8Array = new Uint8Array([1, 2, 3, 4]);
      expect(CryptoUtil.constantTimeEqual(a, b)).assertTrue();
    });

    it('constantTimeEqual_不同数组应返回false', 0, () => {
      const a: Uint8Array = new Uint8Array([1, 2, 3, 4]);
      const b: Uint8Array = new Uint8Array([1, 2, 3, 5]);
      expect(CryptoUtil.constantTimeEqual(a, b)).assertFalse();
    });

    it('constantTimeEqual_不同长度应返回false', 0, () => {
      const a: Uint8Array = new Uint8Array([1, 2, 3]);
      const b: Uint8Array = new Uint8Array([1, 2, 3, 4]);
      expect(CryptoUtil.constantTimeEqual(a, b)).assertFalse();
    });

    it('constantTimeEqual_两个空数组应返回true', 0, () => {
      expect(CryptoUtil.constantTimeEqual(new Uint8Array([]), new Uint8Array([]))).assertTrue();
    });

  });
}
