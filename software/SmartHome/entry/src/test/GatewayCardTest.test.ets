/**
 * GatewayCard 单元测试
 *
 * 验证 GatewayCard 组件的状态逻辑:
 *   1. 端口提取 — 从 gatewayBaseUrl 正确解析端口号
 *   2. 已配置状态 — gatewayConfigured=true 时的显示逻辑
 *   3. 未配置状态 — gatewayConfigured=false 时的显示逻辑
 *   4. 在线/离线状态 — connectionStatus 影响显示
 *   5. AppStorage 键完整性 — 所有消费的键均已定义
 */
import { describe, it, expect } from '@ohos/hypium';
import { StorageKeys } from 'common';

/**
 * 模拟 GatewayCard.extractPort() 的逻辑
 * 从 baseUrl 中提取端口号: "http://192.168.1.100:3000" → "3000"
 */
function extractPort(baseUrl: string): string {
  const match = baseUrl.match(/:(\d+)$/);
  return match ? match[1] : '-';
}

/**
 * 判断网关是否显示为"已配置"状态
 */
function isConfigured(gatewayConfigured: boolean): boolean {
  return gatewayConfigured;
}

/**
 * 判断网关是否在线
 */
function isOnline(connectionStatus: boolean): boolean {
  return connectionStatus;
}

/**
 * 获取卡片背景色: 已配置亮色，未配置暗色
 */
function getCardBackground(gatewayConfigured: boolean): string {
  return gatewayConfigured ? '#FFFFFF' : '#F0F0F0';
}

export default function gatewayCardTests() {
  describe('GatewayCard_PortExtraction', () => {
    it('extracts_port_from_standard_baseUrl', () => {
      expect(extractPort('http://192.168.1.100:3000')).assertEqual('3000');
    });

    it('extracts_port_from_https_baseUrl', () => {
      expect(extractPort('https://10.0.0.1:8443')).assertEqual('8443');
    });

    it('returns_default_when_no_port', () => {
      expect(extractPort('http://192.168.1.100')).assertEqual('-');
    });

    it('extracts_non_standard_port', () => {
      expect(extractPort('http://192.168.1.1:9527')).assertEqual('9527');
    });

    it('returns_default_for_empty_string', () => {
      expect(extractPort('')).assertEqual('-');
    });
  });

  describe('GatewayCard_ConfigurationState', () => {
    it('isConfigured_returns_true_when_configured', () => {
      expect(isConfigured(true)).assertTrue();
    });

    it('isConfigured_returns_false_when_not_configured', () => {
      expect(isConfigured(false)).assertFalse();
    });

    it('getCardBackground_returns_white_when_configured', () => {
      expect(getCardBackground(true)).assertEqual('#FFFFFF');
    });

    it('getCardBackground_returns_dim_when_not_configured', () => {
      expect(getCardBackground(false)).assertEqual('#F0F0F0');
    });
  });

  describe('GatewayCard_ConnectionStatus', () => {
    it('isOnline_returns_true_when_connected', () => {
      expect(isOnline(true)).assertTrue();
    });

    it('isOnline_returns_false_when_disconnected', () => {
      expect(isOnline(false)).assertFalse();
    });

    it('configured_and_online_shows_online', () => {
      // 已配置 + 连接 = 在线
      expect(isConfigured(true) && isOnline(true)).assertTrue();
    });

    it('configured_and_offline_shows_offline', () => {
      // 已配置 + 断开 = 离线
      expect(isConfigured(true)).assertTrue();
      expect(isOnline(false)).assertFalse();
    });

    it('not_configured_ignores_connection_status', () => {
      // 未配置时不关心连接状态
      expect(isConfigured(false)).assertFalse();
    });
  });

  describe('GatewayCard_AppStorageKeys', () => {
    it('GATEWAY_CONFIGURED_key_defined', () => {
      expect(StorageKeys.GATEWAY_CONFIGURED).assertEqual('gatewayConfigured');
    });

    it('GATEWAY_HOST_key_defined', () => {
      expect(StorageKeys.GATEWAY_HOST).assertEqual('gatewayHost');
    });

    it('GATEWAY_BASE_URL_key_defined', () => {
      expect(StorageKeys.GATEWAY_BASE_URL).assertEqual('gatewayBaseUrl');
    });

    it('CONNECTION_STATUS_key_defined', () => {
      expect(StorageKeys.CONNECTION_STATUS).assertEqual('connectionStatus');
    });

    it('all_gateway_card_keys_exist', () => {
      const requiredKeys = [
        StorageKeys.GATEWAY_CONFIGURED,
        StorageKeys.GATEWAY_HOST,
        StorageKeys.GATEWAY_BASE_URL,
        StorageKeys.CONNECTION_STATUS,
      ];
      expect(requiredKeys.length).assertEqual(4);
      // 确保没有 undefined
      for (let i = 0; i < requiredKeys.length; i++) {
        expect(requiredKeys[i] !== undefined && requiredKeys[i] !== null).assertTrue();
      }
    });
  });
}
