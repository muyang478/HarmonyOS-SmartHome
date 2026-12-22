/**
 * HuksKeyManager 单元测试
 *
 * 验证 HUKS 密钥管理服务的核心逻辑:
 *   1. makeAlias() → 正确的别名格式 iot_aes_{deviceId}
 *   2. 单例模式
 *
 * 注: generateAndExportKey() / isKeyExists() / deleteKey() / importKeyToHuks()
 *    依赖 @ohos.security.huks 和 cryptoFramework 平台 API，
 *    需要在真实鸿蒙设备 (TEE) 上通过 ohosTest 集成测试验证。
 */
import { describe, it, expect } from '@ohos/hypium';
import { HuksKeyManager } from 'common';

export default function HuksKeyManagerTest(): void {
  describe('HuksKeyManager', () => {

    it('should_be_singleton', 0, () => {
      const m1: HuksKeyManager = HuksKeyManager.getInstance();
      const m2: HuksKeyManager = HuksKeyManager.getInstance();
      expect(m1 === m2).assertTrue();
    });

    it('makeAlias_should_produce_iot_aes_prefix', 0, () => {
      const alias: string = HuksKeyManager.makeAlias('light_a2b');
      expect(alias).assertEqual('iot_aes_light_a2b');
    });

    it('makeAlias_should_handle_deviceId_with_hyphens', 0, () => {
      const alias: string = HuksKeyManager.makeAlias('air-conditioner-01');
      expect(alias).assertEqual('iot_aes_air-conditioner-01');
    });

    it('makeAlias_should_handle_empty_deviceId', 0, () => {
      const alias: string = HuksKeyManager.makeAlias('');
      expect(alias).assertEqual('iot_aes_');
    });

    it('makeAlias_should_handle_numeric_deviceId', 0, () => {
      const alias: string = HuksKeyManager.makeAlias('12345');
      expect(alias).assertEqual('iot_aes_12345');
    });
  });
}
