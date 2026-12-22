/**
 * GatewayDiscoverer 集成测试
 *
 * 验证网关自动发现器的核心解析逻辑:
 *   1. parseGatewayMessage → 合法网关广播 JSON 完整解析
 *   2. 过滤非法消息: 非 smarthome-gateway 服务 / 缺少 host / 无效 JSON / 空字符串
 *   3. 默认值处理: 缺少 port → 3000 / 缺少 httpsPort → 退回到 port / 缺少 version → 1.0.0
 *   4. 单例模式
 *
 * 网关广播协议中 httpsPort 字段仅在 HTTPS 实际启用时才出现，APP 通过 httpsPort>0 判断是否使用 HTTPS/WSS，

 * 否则使用 HTTP/WS。
 *
 * 运行方式: DevEco Studio → 右键 entry → Run 'OhosTest'
 */
import { describe, it, expect } from '@ohos/hypium';
import { GatewayDiscoverer, GatewayInfo } from 'common';

function makeMessage(host: string, port: number, httpsPort: number, version: string): string {
  const msg: Record<string, ESObject> = {};
  msg['service'] = 'smarthome-gateway';
  msg['host'] = host;
  msg['port'] = port;
  msg['httpsPort'] = httpsPort;
  msg['version'] = version;
  msg['timestamp'] = 1701234567890;
  return JSON.stringify(msg);
}

export default function gatewayDiscovererIntegrationTest(): void {
  describe('GatewayDiscoverer_Integration', () => {

    let discoverer: GatewayDiscoverer;

    it('单例模式_getInstance应返回同一实例', 0, () => {
      const d1: GatewayDiscoverer = GatewayDiscoverer.getInstance();
      const d2: GatewayDiscoverer = GatewayDiscoverer.getInstance();
      expect(d1 === d2).assertTrue();
      discoverer = d1;
    });

    it('parseGatewayMessage_完整JSON应正确解析', 0, () => {
      const json: string = makeMessage('192.168.1.100', 3000, 3443, '1.0.0');
      const gw: GatewayInfo | null = discoverer.parseGatewayMessage(json);
      expect(gw !== null).assertTrue();
      expect(gw!.host).assertEqual('192.168.1.100');
      expect(gw!.port).assertEqual(3000);
      expect(gw!.httpsPort).assertEqual(3443);
      expect(gw!.version).assertEqual('1.0.0');
    });

    it('parseGatewayMessage_非gateway服务应返回null', 0, () => {
      const msg: Record<string, ESObject> = {};
      msg['service'] = 'other-service';
      msg['host'] = '192.168.1.100';
      const gw: GatewayInfo | null = discoverer.parseGatewayMessage(JSON.stringify(msg));
      expect(gw === null).assertTrue();
    });

    it('parseGatewayMessage_缺少service字段应返回null', 0, () => {
      const msg: Record<string, ESObject> = {};
      msg['host'] = '192.168.1.100';
      const gw: GatewayInfo | null = discoverer.parseGatewayMessage(JSON.stringify(msg));
      expect(gw === null).assertTrue();
    });

    it('parseGatewayMessage_缺少host字段应返回null', 0, () => {
      const msg: Record<string, ESObject> = {};
      msg['service'] = 'smarthome-gateway';
      msg['port'] = 3000;
      const gw: GatewayInfo | null = discoverer.parseGatewayMessage(JSON.stringify(msg));
      expect(gw === null).assertTrue();
    });

    it('parseGatewayMessage_无效JSON应返回null', 0, () => {
      const gw: GatewayInfo | null = discoverer.parseGatewayMessage('not valid json {{{');
      expect(gw === null).assertTrue();
    });

    it('parseGatewayMessage_空字符串应返回null', 0, () => {
      const gw: GatewayInfo | null = discoverer.parseGatewayMessage('');
      expect(gw === null).assertTrue();
    });

    it('parseGatewayMessage_缺少port应默认3000且httpsPort为0', 0, () => {
      const msg: Record<string, ESObject> = {};
      msg['service'] = 'smarthome-gateway';
      msg['host'] = '192.168.1.50';
      const gw: GatewayInfo | null = discoverer.parseGatewayMessage(JSON.stringify(msg));
      expect(gw !== null).assertTrue();
      expect(gw!.port).assertEqual(3000);
      expect(gw!.httpsPort).assertEqual(0);
    });

    it('parseGatewayMessage_缺少httpsPort应为0', 0, () => {
      const msg: Record<string, ESObject> = {};
      msg['service'] = 'smarthome-gateway';
      msg['host'] = '192.168.1.200';
      msg['port'] = 5000;
      const gw: GatewayInfo | null = discoverer.parseGatewayMessage(JSON.stringify(msg));
      expect(gw !== null).assertTrue();
      expect(gw!.port).assertEqual(5000);
      expect(gw!.httpsPort).assertEqual(0);
    });

    it('parseGatewayMessage_缺少version应默认1.0.0', 0, () => {
      const json: string = makeMessage('192.168.1.100', 3000, 3443, '');
      const gw: GatewayInfo | null = discoverer.parseGatewayMessage(json);
      expect(gw !== null).assertTrue();
      expect(gw!.version).assertEqual('1.0.0');
    });

    it('isActive_初始状态应为false', 0, () => {
      expect(discoverer.isActive()).assertFalse();
    });

    it('parseGatewayMessage_仅HTTP无HTTPS时httpsPort应为0', 0, () => {
      const msg: Record<string, ESObject> = {};
      msg['service'] = 'smarthome-gateway';
      msg['host'] = '192.168.1.100';
      msg['port'] = 3000;
      const gw: GatewayInfo | null = discoverer.parseGatewayMessage(JSON.stringify(msg));
      expect(gw !== null).assertTrue();
      expect(gw!.port).assertEqual(3000);
      expect(gw!.httpsPort).assertEqual(0);
    });

    it('parseGatewayMessage_host为空字符串应返回null', 0, () => {
      const json: string = makeMessage('', 3000, 3443, '1.0.0');
      const gw: GatewayInfo | null = discoverer.parseGatewayMessage(json);
      expect(gw === null).assertTrue();
    });

    it('parseGatewayMessage_service为null应返回null', 0, () => {
      const msg: Record<string, ESObject> = {};
      msg['service'] = null;
      msg['host'] = '192.168.1.100';
      const gw: GatewayInfo | null = discoverer.parseGatewayMessage(JSON.stringify(msg));
      expect(gw === null).assertTrue();
    });

    it('parseGatewayMessage_host类型非string应返回null', 0, () => {
      const msg: Record<string, ESObject> = {};
      msg['service'] = 'smarthome-gateway';
      msg['host'] = 12345;
      const gw: GatewayInfo | null = discoverer.parseGatewayMessage(JSON.stringify(msg));
      expect(gw === null).assertTrue();
    });

    it('parseGatewayMessage_httpsPort为0时应识别为纯HTTP', 0, () => {
      const json: string = makeMessage('10.0.0.5', 3000, 0, '1.0.0');
      const gw: GatewayInfo | null = discoverer.parseGatewayMessage(json);
      expect(gw !== null).assertTrue();
      expect(gw!.httpsPort).assertEqual(0);
    });

  });
}
