// ============================================================
// common/security/CryptoUtil.ets
// 加密工具 — Base64 编解码、字符串转换、哈希计算
//

//
// 纯逻辑实现，不依赖平台特定 API（Base64/UTF-8 均为手写实现），
// 在真机运行与本地单元测试中行为一致。
// ============================================================

const BASE64_ALPHABET = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';

/**
 * 加密工具类
 */
export class CryptoUtil {

  // ============================================================
  // Base64 编解码
  // ============================================================

  static encodeBase64(data: Uint8Array): string {
    const len = data.length;
    let result = '';
    for (let i = 0; i < len; i += 3) {
      const b1 = data[i];
      const b2 = i + 1 < len ? data[i + 1] : 0;
      const b3 = i + 2 < len ? data[i + 2] : 0;
      const enc1 = b1 >> 2;
      const enc2 = ((b1 & 3) << 4) | (b2 >> 4);
      const enc3 = ((b2 & 15) << 2) | (b3 >> 6);
      const enc4 = b3 & 63;
      result += BASE64_ALPHABET.charAt(enc1) + BASE64_ALPHABET.charAt(enc2);
      result += i + 1 < len ? BASE64_ALPHABET.charAt(enc3) : '=';
      result += i + 2 < len ? BASE64_ALPHABET.charAt(enc4) : '=';
    }
    return result;
  }

  static decodeBase64(base64Str: string): Uint8Array {
    let str = base64Str.replace(/[^A-Za-z0-9+/=]/g, '');
    let padding = 0;
    if (str.endsWith('==')) {
      padding = 2;
    } else if (str.endsWith('=')) {
      padding = 1;
    }
    const totalLen = str.length;
    str = str.substring(0, totalLen - padding);
    const len = str.length;
    const outLen = (totalLen / 4) * 3 - padding;
    const result = new Uint8Array(outLen);
    let outIdx = 0;
    for (let i = 0; i < len; i += 4) {
      const enc1 = BASE64_ALPHABET.indexOf(str.charAt(i));
      const enc2 = BASE64_ALPHABET.indexOf(str.charAt(i + 1));
      const enc3 = BASE64_ALPHABET.indexOf(str.charAt(i + 2));
      const enc4 = BASE64_ALPHABET.indexOf(str.charAt(i + 3));
      const b1 = (enc1 << 2) | (enc2 >> 4);
      const b2 = ((enc2 & 15) << 4) | (enc3 >> 2);
      const b3 = ((enc3 & 3) << 6) | enc4;
      if (outIdx < outLen) {
        result[outIdx++] = b1;
      }
      if (outIdx < outLen) {
        result[outIdx++] = b2;
      }
      if (outIdx < outLen) {
        result[outIdx++] = b3;
      }
    }
    return result;
  }

  // ============================================================
  // 数组操作
  // ============================================================

  static concatArrays(a: Uint8Array, b: Uint8Array): Uint8Array {
    const result = new Uint8Array(a.length + b.length);
    result.set(a, 0);
    result.set(b, a.length);
    return result;
  }

  static secureWipe(data: Uint8Array): void {
    for (let i = 0; i < data.length; i++) {
      data[i] = 0;
    }
  }

  // ============================================================
  // 编码转换 (UTF-8 纯 JS 实现)
  // ============================================================

  static stringToBytes(str: string): Uint8Array {
    const utf8: number[] = [];
    for (let i = 0; i < str.length; i++) {
      let charCode = str.charCodeAt(i);
      if (charCode >= 0xD800 && charCode <= 0xDBFF) {
        const low = str.charCodeAt(i + 1);
        if (low >= 0xDC00 && low <= 0xDFFF) {
          charCode = 0x10000 + ((charCode - 0xD800) * 0x400) + (low - 0xDC00);
          i++;
        }
      }
      if (charCode < 0x80) {
        utf8.push(charCode);
      } else if (charCode < 0x800) {
        utf8.push(0xC0 | (charCode >> 6));
        utf8.push(0x80 | (charCode & 0x3F));
      } else if (charCode < 0x10000) {
        utf8.push(0xE0 | (charCode >> 12));
        utf8.push(0x80 | ((charCode >> 6) & 0x3F));
        utf8.push(0x80 | (charCode & 0x3F));
      } else {
        utf8.push(0xF0 | (charCode >> 18));
        utf8.push(0x80 | ((charCode >> 12) & 0x3F));
        utf8.push(0x80 | ((charCode >> 6) & 0x3F));
        utf8.push(0x80 | (charCode & 0x3F));
      }
    }
    return new Uint8Array(utf8);
  }

  static bytesToString(bytes: Uint8Array): string {
    let result = '';
    let i = 0;
    while (i < bytes.length) {
      const b1 = bytes[i++];
      let codePoint: number;
      if (b1 < 0x80) {
        codePoint = b1;
      } else if ((b1 & 0xE0) === 0xC0) {
        codePoint = ((b1 & 0x1F) << 6) | (bytes[i++] & 0x3F);
      } else if ((b1 & 0xF0) === 0xE0) {
        codePoint = ((b1 & 0x0F) << 12) | ((bytes[i++] & 0x3F) << 6) | (bytes[i++] & 0x3F);
      } else {
        codePoint = ((b1 & 0x07) << 18) | ((bytes[i++] & 0x3F) << 12) |
          ((bytes[i++] & 0x3F) << 6) | (bytes[i++] & 0x3F);
      }
      if (codePoint > 0xFFFF) {
        result += String.fromCharCode(0xD800 + ((codePoint - 0x10000) >> 10));
        result += String.fromCharCode(0xDC00 + ((codePoint - 0x10000) & 0x3FF));
      } else {
        result += String.fromCharCode(codePoint);
      }
    }
    return result;
  }

  static arrayBufferToBytes(buffer: ArrayBuffer): Uint8Array {
    return new Uint8Array(buffer);
  }

  // ============================================================
  // 哈希
  // ============================================================

  static hashString(str: string): number {
    let hash = 5381;
    for (let i = 0; i < str.length; i++) {
      hash = ((hash << 5) + hash) + str.charCodeAt(i);
      hash = hash & hash;
    }
    return hash >>> 0;
  }

  // ============================================================
  // 安全比较
  // ============================================================

  static constantTimeEqual(a: Uint8Array, b: Uint8Array): boolean {
    if (a.length !== b.length) {
      return false;
    }
    let diff = 0;
    for (let i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff === 0;
  }
}
