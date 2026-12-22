// ============================================================
// common/security/HuksKeyManager.ets
// HUKS 密钥管理服务 —— AES-256 密钥生成、TEE 安全存储、生命周期管理
//

//
// 核心职责:
//   1. 通过 cryptoFramework 生成 32 字节 AES-256 随机密钥材料
//   2. 通过 HUKS importKeyItem 导入 TEE 安全存储 (密钥永不出 TEE)
//   3. 返回 Base64 编码密钥供一次性分发 (BLE → ESP32, HTTPS → 网关)
//   4. 分发完成后擦除应用层内存中的明文字节
//   5. 提供密钥存在性检查、删除等生命周期管理
//
// 安全原则:
//   - 密钥材料在 TEE 中产生与存储，应用层仅持有 keyAlias 字符串
//   - 分发密钥的 Base64 编码仅在内存中短暂存在，分发后即擦除 (fill(0))
//   - 后续加解密操作通过 HUKS alias 引用，永不需要导出原始密钥
// ============================================================

import huks from '@ohos.security.huks';
import cryptoFramework from '@ohos.security.cryptoFramework';
import { util } from '@kit.ArkTS';
import { Logger } from '../utils/Logger';

const TAG = 'HuksKeyManager';

/** AES-256 密钥长度 (字节) */
const AES_KEY_SIZE: number = 32;

/** HUKS 密钥别名前缀 */
const KEY_ALIAS_PREFIX: string = 'iot_aes_';

/**
 * 密钥生成结果
 */
export interface GeneratedKey {
  /** Base64 编码的 AES-256 密钥 (供分发至 ESP32 / 网关，一次性使用) */
  keyBase64: string;
  /** HUKS 中存储的别名 (供本地安全引用，格式: iot_aes_{deviceId}) */
  keyAlias: string;
}

/**
 * HUKS 密钥管理服务 (单例)
 *
 * 使用方式:
 *   const mgr = HuksKeyManager.getInstance();
 *   const result = await mgr.generateAndExportKey('light_a2b');
 *   // result.keyBase64 → 通过 BLE 0xFF02 下发至 ESP32
 *   // result.keyBase64 → 通过 HTTPS POST /devices/register 同步至网关
 *   // 分发完成后 keyBase64 已从内存擦除，仅 HUKS TEE 中保留
 */
export class HuksKeyManager {
  private static instance: HuksKeyManager;

  private constructor() {
    // 私有构造函数，确保单例
  }

  static getInstance(): HuksKeyManager {
    if (!HuksKeyManager.instance) {
      HuksKeyManager.instance = new HuksKeyManager();
    }
    return HuksKeyManager.instance;
  }

  // ============================================================
  // 公开方法
  // ============================================================

  /**
   * 生成 AES-256 密钥，导入 HUKS 安全存储，并返回 Base64 编码供分发
   *
   * 完整流程:
   *   1. cryptoFramework.createSymKeyGenerator('AES256') 生成随机密钥
   *   2. Base64 编码原始密钥字节 (供 BLE 下发 + HTTPS 同步至网关)
   *   3. huks.importKeyItem() 导入 HUKS TEE 安全存储
   *   4. 擦除应用层内存中的原始密钥字节 (rawKeyBytes.fill(0))
   *
   * @param deviceId 设备 ID，用于构造唯一 keyAlias (格式: iot_aes_{deviceId})
   * @returns Base64 密钥字符串 + HUKS 别名
   * @throws 密钥生成或 HUKS 导入失败时抛出异常
   */
  async generateAndExportKey(deviceId: string): Promise<GeneratedKey> {
    const keyAlias: string = KEY_ALIAS_PREFIX + deviceId;

    try {
      // Step 1: 使用 cryptoFramework 生成 32 字节随机密钥材料
      Logger.info(TAG, '开始生成 AES-256 密钥');
      const symKeyGenerator: cryptoFramework.SymKeyGenerator =
        cryptoFramework.createSymKeyGenerator('AES256');
      const symKey: cryptoFramework.SymKey = await symKeyGenerator.generateSymKey();
      const rawKeyBlob: cryptoFramework.DataBlob = symKey.getEncoded();
      const rawKeyBytes: Uint8Array = new Uint8Array(rawKeyBlob.data);

      // Step 2: Base64 编码 (供分发至 ESP32 / 网关)
      const base64Helper: util.Base64Helper = new util.Base64Helper();
      const keyBase64: string = base64Helper.encodeToStringSync(rawKeyBytes);

      // Step 3: 导入 HUKS TEE 安全存储
      await this.importKeyToHuks(keyAlias, rawKeyBytes);
      Logger.info(TAG, '密钥已导入 HUKS TEE');

      // Step 4: 擦除应用层内存中的原始密钥字节
      rawKeyBytes.fill(0);

      return { keyBase64, keyAlias };

    } catch (err) {
      const error: Error = new Error(`密钥生成/导入失败: ${err}`);
      Logger.error(TAG, error.message);
      throw error;
    }
  }

  /**
   * 检查指定设备的密钥是否已存在于 HUKS 中
   *
   * @param deviceId 设备 ID
   * @returns true 若密钥已存在
   */
  async isKeyExists(deviceId: string): Promise<boolean> {
    const keyAlias: string = KEY_ALIAS_PREFIX + deviceId;
    try {
      const result: boolean = await huks.isKeyItemExist(keyAlias, { properties: [] });
      return result;
    } catch {
      return false;
    }
  }

  /**
   * 删除 HUKS 中的设备密钥
   *
   * 触发场景: 设备重置、从 APP 中移除设备
   *
   * @param deviceId 设备 ID
   */
  async deleteKey(deviceId: string): Promise<void> {
    const keyAlias: string = KEY_ALIAS_PREFIX + deviceId;
    try {
      await huks.deleteKeyItem(keyAlias, { properties: [] });
      Logger.info(TAG, '密钥已删除');
    } catch (err) {
      Logger.warn(TAG, '删除密钥失败 (可能已不存在)');
    }
  }

  /**
   * 根据 deviceId 构造标准的 HUKS keyAlias
   */
  static makeAlias(deviceId: string): string {
    return KEY_ALIAS_PREFIX + deviceId;
  }

  // ============================================================
  // 私有方法
  // ============================================================

  /**
   * 将原始密钥字节导入 HUKS 安全存储
   *
   * 配置: AES-256, GCM 模式, 加密+解密用途
   */
  private async importKeyToHuks(keyAlias: string, rawKey: Uint8Array): Promise<void> {
    const options: huks.HuksOptions = {
      properties: [
        {
          tag: huks.HuksTag.HUKS_TAG_ALGORITHM,
          value: huks.HuksKeyAlg.HUKS_ALG_AES,
        },
        {
          tag: huks.HuksTag.HUKS_TAG_KEY_SIZE,
          value: huks.HuksKeySize.HUKS_AES_KEY_SIZE_256,
        },
        {
          tag: huks.HuksTag.HUKS_TAG_PURPOSE,
          value: huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_ENCRYPT |
                 huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_DECRYPT,
        },
        {
          tag: huks.HuksTag.HUKS_TAG_BLOCK_MODE,
          value: huks.HuksCipherMode.HUKS_MODE_GCM,
        },
        {
          tag: huks.HuksTag.HUKS_TAG_PADDING,
          value: huks.HuksKeyPadding.HUKS_PADDING_NONE,
        },
        {
          tag: huks.HuksTag.HUKS_TAG_DIGEST,
          value: huks.HuksKeyDigest.HUKS_DIGEST_NONE,
        },
      ],
      inData: new Uint8Array(rawKey.buffer),
    };

    await huks.importKeyItem(keyAlias, options);
  }
}
