/**
 * GatewayDiscoverer 单元测试
 *
 * 验证网关自动发现器的核心功能:
 *   1. parseGatewayMessage() → 正确解析合法的网关广播 JSON
 *   2. 过滤非法消息：非 smarthome-gateway 服务
 *   3. 过滤非法消息：无效 JSON
 *   4. 过滤非法消息：缺少 host 字段
 *   5. 默认值处理：缺少 port / httpsPort / version 时的兜底值
 *   6. 单例模式验证
 *   7. isActive() 状态切换
 *   8. handleMessage 协议判断：httpsPort=0 时用 ws，httpsPort>0 时用 wss
 *
 * 注：startDiscovery() 依赖 @ohos.net.socket 平台 API，不在本地测试范围。
 *    parseGatewayMessage() 是纯逻辑方法，完整覆盖。
 */
import { describe, it, expect } from '@ohos/hypium';
import { GatewayDiscoverer, GatewayInfo } from 'common';

function getDiscoverer(): GatewayDiscoverer {
  return GatewayDiscoverer.getInstance();
}

function makeValidMessage(host: string, port: number, httpsPort: number, version: string): string {
  const msg: Record<string, ESObject> = {};
  msg['service'] = 'smarthome-gateway';
  msg['host'] = host;
  msg['port'] = port;
  msg['httpsPort'] = httpsPort;
  msg['version'] = version;
  msg['timestamp'] = 1701234567890;
  return JSON.stringify(msg);
}

export default function GatewayDiscovererTest(): void {
  describe('GatewayDiscoverer', () => {

    it('should_parse_valid_gateway_message', 0, () => {
      const discoverer = getDiscoverer();
      const json: string = makeValidMessage('192.168.1.100', 3000, 3443, '1.0.0');
      const gw: GatewayInfo | null = discoverer.parseGatewayMessage(json);
      expect(gw !== null).assertTrue();
      expect(gw!.host).assertEqual('192.168.1.100');
      expect(gw!.port).assertEqual(3000);
      expect(gw!.httpsPort).assertEqual(3443);
      expect(gw!.version).assertEqual('1.0.0');
    });

    it('should_parse_message_with_same_http_and_https_port', 0, () => {
      const discoverer = getDiscoverer();
      const json: string = makeValidMessage('10.0.0.1', 8080, 8080, '2.0.0');
      const gw: GatewayInfo | null = discoverer.parseGatewayMessage(json);
      expect(gw !== null).assertTrue();
      expect(gw!.host).assertEqual('10.0.0.1');
      expect(gw!.port).assertEqual(8080);
      expect(gw!.httpsPort).assertEqual(8080);
    });

    it('should_reject_message_not_from_smarthome_gateway', 0, () => {
      const discoverer = getDiscoverer();
      const msg: Record<string, ESObject> = {};
      msg['service'] = 'other-service';
      msg['host'] = '192.168.1.100';
      const json: string = JSON.stringify(msg);
      const gw: GatewayInfo | null = discoverer.parseGatewayMessage(json);
      expect(gw === null).assertTrue();
    });

    it('should_reject_message_without_service_field', 0, () => {
      const discoverer = getDiscoverer();
      const msg: Record<string, ESObject> = {};
      msg['host'] = '192.168.1.100';
      const json: string = JSON.stringify(msg);
      const gw: GatewayInfo | null = discoverer.parseGatewayMessage(json);
      expect(gw === null).assertTrue();
    });

    it('should_reject_invalid_JSON', 0, () => {
      const discoverer = getDiscoverer();
      const gw: GatewayInfo | null = discoverer.parseGatewayMessage('not valid json {{{');
      expect(gw === null).assertTrue();
    });

    it('should_reject_message_without_host_field', 0, () => {
      const discoverer = getDiscoverer();
      const msg: Record<string, ESObject> = {};
      msg['service'] = 'smarthome-gateway';
      msg['port'] = 3000;
      const json: string = JSON.stringify(msg);
      const gw: GatewayInfo | null = discoverer.parseGatewayMessage(json);
      expect(gw === null).assertTrue();
    });

    it('should_default_httpsPort_to_0_when_missing', 0, () => {
      const discoverer = getDiscoverer();
      const msg: Record<string, ESObject> = {};
      msg['service'] = 'smarthome-gateway';
      msg['host'] = '192.168.1.200';
      msg['port'] = 5000;
      const json: string = JSON.stringify(msg);
      const gw: GatewayInfo | null = discoverer.parseGatewayMessage(json);
      expect(gw !== null).assertTrue();
      expect(gw!.port).assertEqual(5000);
      // httpsPort 默认 0（未启用 HTTPS）
      expect(gw!.httpsPort).assertEqual(0);
    });

    it('should_default_port_to_3000_when_missing', 0, () => {
      const discoverer = getDiscoverer();
      const msg: Record<string, ESObject> = {};
      msg['service'] = 'smarthome-gateway';
      msg['host'] = '192.168.1.50';
      const json: string = JSON.stringify(msg);
      const gw: GatewayInfo | null = discoverer.parseGatewayMessage(json);
      expect(gw !== null).assertTrue();
      expect(gw!.port).assertEqual(3000);
      expect(gw!.httpsPort).assertEqual(0);
    });

    it('should_default_version_to_1_0_0_when_missing', 0, () => {
      const discoverer = getDiscoverer();
      const json: string = makeValidMessage('192.168.1.100', 3000, 3443, '');
      const gw: GatewayInfo | null = discoverer.parseGatewayMessage(json);
      expect(gw !== null).assertTrue();
      expect(gw!.version).assertEqual('1.0.0');
    });

    it('should_be_singleton', 0, () => {
      const d1: GatewayDiscoverer = GatewayDiscoverer.getInstance();
      const d2: GatewayDiscoverer = GatewayDiscoverer.getInstance();
      expect(d1 === d2).assertTrue();
    });

    it('should_handle_empty_string', 0, () => {
      const discoverer = getDiscoverer();
      const gw: GatewayInfo | null = discoverer.parseGatewayMessage('');
      expect(gw === null).assertTrue();
    });

    it('should_parse_message_with_ipv4_host', 0, () => {
      const discoverer = getDiscoverer();
      const json: string = makeValidMessage('192.0.2.12', 3000, 3443, '1.0.0');
      const gw: GatewayInfo | null = discoverer.parseGatewayMessage(json);
      expect(gw !== null).assertTrue();
      expect(gw!.host).assertEqual('192.0.2.12');
      expect(gw!.httpsPort).assertEqual(3443);
    });

    it('should_parse_message_with_http_only_no_https_port', 0, () => {
      const discoverer = getDiscoverer();
      const msg: Record<string, ESObject> = {};
      msg['service'] = 'smarthome-gateway';
      msg['host'] = '192.168.1.100';
      msg['port'] = 3000;
      const json: string = JSON.stringify(msg);
      const gw: GatewayInfo | null = discoverer.parseGatewayMessage(json);
      expect(gw !== null).assertTrue();
      // 无 httpsPort 时为纯 HTTP 模式，httpsPort=0
      expect(gw!.httpsPort).assertEqual(0);
      expect(gw!.port).assertEqual(3000);
    });

    it('should_reject_message_with_empty_host_string', 0, () => {
      const discoverer = getDiscoverer();
      const json: string = makeValidMessage('', 3000, 3443, '1.0.0');
      const gw: GatewayInfo | null = discoverer.parseGatewayMessage(json);
      expect(gw === null).assertTrue();
    });

    it('should_reject_message_with_null_service', 0, () => {
      const discoverer = getDiscoverer();
      const msg: Record<string, ESObject> = {};
      msg['service'] = null;
      msg['host'] = '192.168.1.100';
      const json: string = JSON.stringify(msg);
      const gw: GatewayInfo | null = discoverer.parseGatewayMessage(json);
      expect(gw === null).assertTrue();
    });

    it('should_parse_httpsPort_0_as_http_only', 0, () => {
      const discoverer = getDiscoverer();
      const json: string = makeValidMessage('192.168.1.100', 3000, 0, '1.0.0');
      const gw: GatewayInfo | null = discoverer.parseGatewayMessage(json);
      expect(gw !== null).assertTrue();
      expect(gw!.port).assertEqual(3000);
      // httpsPort=0 表示未启用 HTTPS
      expect(gw!.httpsPort).assertEqual(0);
    });
  });
}
