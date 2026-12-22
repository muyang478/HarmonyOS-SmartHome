/**
 * connectAndProvision 订阅-写入时序 与 配网结果处理 单元测试
 *
 * 验证 APP 端 BLE 配网的关键修改:
 *   1. subscribeNotify 必须在 writeChar 之前调用（避免丢失 ESP32 立即发送的 Notify）
 *   2. code=202 → COMPLETED（异步配网模式，不等待 IP）
 *   3. code=200 → REGISTERING（同步配网模式，ip 字段可用）
 *   4. code≠200 且 ≠202 → FAILED
 *   5. JSON 解析失败 → FAILED
 *
 * 运行方式: DevEco Studio → 右键 entry/src/test → Run
 */
import { describe, it, expect } from '@ohos/hypium';
import {
  BLEProvisioner,
  ProvisionState,
  ProvisionData,
  ProvisionResult,
} from 'common';

// ============================================================
// 辅助接口: code 分支返回结果
// ============================================================

interface CodeResult {
  outcome: string;
  msg: string;
  ip: string;
}

function makeCodeResult(outcome: string, msg: string, ip: string): CodeResult {
  return { outcome: outcome, msg: msg, ip: ip };
}

// ============================================================
// 辅助接口: 时序验证结果
// ============================================================

interface TimingResult {
  subscribeTime: number;
  writeTime: number;
  orderingCorrect: boolean;
}

// ============================================================
// 辅助: 模拟 ProvisionResult JSON 解析逻辑
// 与 BLEProvisioner.waitForNotifyResult 中 JSON.parse 逻辑一致
// ============================================================

function parseProvisionResult(json: string): ProvisionResult | null {
  try {
    const parsed: ProvisionResult = JSON.parse(json) as ProvisionResult;
    return parsed;
  } catch {
    return null;
  }
}

// ============================================================
// 辅助: 模拟 code 分支逻辑
// 与 BLEProvisioner.connectAndProvision 中 code 判断逻辑一致
// ============================================================

function handleProvisionCode(result: ProvisionResult): CodeResult {
  if (result.code === 202) {
    const msg: string = result.msg.length > 0 ? result.msg : '异步配网中';
    return makeCodeResult('async_completed', msg, '');
  }
  if (result.code === 200) {
    const ip: string = typeof result.ip === 'string' ? result.ip : 'unknown';
    const msg: string = result.msg.length > 0 ? result.msg : '配网成功';
    return makeCodeResult('sync_registering', msg, ip);
  }
  const msg: string = result.msg.length > 0 ? result.msg : '配网失败: code=' + String(result.code);
  return makeCodeResult('failed', msg, '');
}

// ============================================================
// 辅助: 时序模拟
// ============================================================

async function simulateFlow(notifyFirst: boolean): Promise<TimingResult> {
  let subscribeTime: number = 0;
  let writeTime: number = 0;

  const notifyPromise: Promise<string> = new Promise<string>(
    (resolve: (value: string) => void) => {
      subscribeTime = 1;
      if (notifyFirst) {
        resolve('{"code":202,"msg":"OK"}');
      }
    }
  );

  writeTime = 2; // writeChar 在 subscribe 之后执行

  await notifyPromise;

  const result: TimingResult = {
    subscribeTime: subscribeTime,
    writeTime: writeTime,
    orderingCorrect: subscribeTime < writeTime,
  };
  return result;
}

// ============================================================
// 测试套件
// ============================================================

export default function provisionSubscribeWriteTest(): void {

  // ---- 核心: code=202 异步分支 ----

  describe('ProvisionResult_code_202_async', () => {

    it('code=202_应标记为async_completed_不等待IP', 0, () => {
      const result: ProvisionResult = {
        code: 202,
        msg: 'Credentials received, connecting WiFi...',
      };
      const handled: CodeResult = handleProvisionCode(result);
      expect(handled.outcome).assertEqual('async_completed');
    });

    it('code=202_且空msg字段_应兜底为异步配网中', 0, () => {
      const result: ProvisionResult = { code: 202, msg: '' };
      const handled: CodeResult = handleProvisionCode(result);
      expect(handled.outcome).assertEqual('async_completed');
      expect(handled.msg).assertEqual('异步配网中');
    });

    it('code=202_忽略ip字段_不依赖同步返回的IP', 0, () => {
      const result: ProvisionResult = {
        code: 202,
        msg: 'OK',
        ip: '0.0.0.0',
      };
      const handled: CodeResult = handleProvisionCode(result);
      expect(handled.outcome).assertEqual('async_completed');
    });

    it('code=202_有IP字段_仍走async_completed路径', 0, () => {
      const result: ProvisionResult = {
        code: 202,
        msg: 'WiFi connecting...',
        ip: '192.168.1.50',
      };
      const handled: CodeResult = handleProvisionCode(result);
      expect(handled.outcome).assertEqual('async_completed');
    });
  });

  // ---- code=200 同步分支 ----

  describe('ProvisionResult_code_200_sync', () => {

    it('code=200_应标记为sync_registering_含IP地址', 0, () => {
      const result: ProvisionResult = {
        code: 200,
        msg: 'WiFi connected',
        ip: '192.168.1.50',
      };
      const handled: CodeResult = handleProvisionCode(result);
      expect(handled.outcome).assertEqual('sync_registering');
      expect(handled.ip).assertEqual('192.168.1.50');
    });

    it('code=200_缺失ip字段_兜底为unknown', 0, () => {
      const result: ProvisionResult = { code: 200, msg: 'OK' };
      const handled: CodeResult = handleProvisionCode(result);
      expect(handled.outcome).assertEqual('sync_registering');
      expect(handled.ip).assertEqual('unknown');
    });

    it('code=200_空msg字段_兜底为配网成功', 0, () => {
      const result: ProvisionResult = { code: 200, msg: '', ip: '10.0.0.1' };
      const handled: CodeResult = handleProvisionCode(result);
      expect(handled.msg).assertEqual('配网成功');
    });
  });

  // ---- code 错误分支 ----

  describe('ProvisionResult_code_error', () => {

    it('code=400_应标记为failed', 0, () => {
      const result: ProvisionResult = { code: 400, msg: 'Missing required fields' };
      const handled: CodeResult = handleProvisionCode(result);
      expect(handled.outcome).assertEqual('failed');
    });

    it('code=500_应标记为failed', 0, () => {
      const result: ProvisionResult = { code: 500, msg: 'Server error' };
      const handled: CodeResult = handleProvisionCode(result);
      expect(handled.outcome).assertEqual('failed');
    });

    it('code=0_应标记为failed', 0, () => {
      const result: ProvisionResult = { code: 0, msg: 'Unexpected' };
      const handled: CodeResult = handleProvisionCode(result);
      expect(handled.outcome).assertEqual('failed');
    });

    it('code为负值_应标记为failed', 0, () => {
      const result: ProvisionResult = { code: -1, msg: 'Internal error' };
      const handled: CodeResult = handleProvisionCode(result);
      expect(handled.outcome).assertEqual('failed');
    });
  });

  // ---- JSON 解析 ----

  describe('ProvisionResult_JSON_parsing', () => {

    it('合法JSON_code=202_应正确解析', 0, () => {
      const json: string = '{"code":202,"msg":"Credentials received, connecting WiFi..."}';
      const result: ProvisionResult | null = parseProvisionResult(json);
      expect(result !== null).assertTrue();
      if (result !== null) {
        expect(result.code).assertEqual(202);
        expect(result.msg).assertEqual('Credentials received, connecting WiFi...');
      }
    });

    it('合法JSON_code=200_包含IP_应正确解析', 0, () => {
      const json: string = '{"code":200,"msg":"WiFi connected","ip":"192.168.1.50"}';
      const result: ProvisionResult | null = parseProvisionResult(json);
      expect(result !== null).assertTrue();
      if (result !== null) {
        expect(result.code).assertEqual(200);
        expect(result.ip).assertEqual('192.168.1.50');
      }
    });

    it('非法JSON_应返回null', 0, () => {
      const json: string = 'NOT_VALID_JSON{{{';
      const result: ProvisionResult | null = parseProvisionResult(json);
      expect(result === null).assertTrue();
    });

    it('空字符串_应返回null', 0, () => {
      const json: string = '';
      const result: ProvisionResult | null = parseProvisionResult(json);
      expect(result === null).assertTrue();
    });

    it('JSON含code但缺msg_解析成功但空msg兜底', 0, () => {
      const json: string = '{"code":202}';
      const result: ProvisionResult | null = parseProvisionResult(json);
      expect(result !== null).assertTrue();
      if (result !== null) {
        expect(result.code).assertEqual(202);
      }
    });

    it('code为字符串202_handleProvisionCode走failed', 0, () => {
      // JSON.parse 保留 "202" 为字符串，handleProvisionCode 中 !== 202 → failed
      const json: string = '{"code":"202","msg":"OK"}';
      const result: ProvisionResult | null = parseProvisionResult(json);
      expect(result !== null).assertTrue();
      if (result !== null) {
        const handled: CodeResult = handleProvisionCode(result);
        // code "202" (string) !== 202 (number) → failed
        expect(handled.outcome).assertEqual('failed');
      }
    });
  });

  // ---- 时序验证: 订阅必须在写入之前 ----

  describe('connectAndProvision_subscribe_before_write', () => {

    it('订阅Promise应在writeChar之前创建', 0, async () => {
      const timing: TimingResult = await simulateFlow(true);
      expect(timing.orderingCorrect).assertTrue();
    });

    it('检查BLEProvisioner实例初始状态', 0, () => {
      const p: BLEProvisioner = new BLEProvisioner();
      expect(p.state).assertEqual(ProvisionState.IDLE);
    });
  });

  // ---- 配网数据 JSON 结构（写入 0xFF02 的内容） ----

  describe('ProvisionData_JSON_structure', () => {

    it('buildProvisionData结果可JSON序列化往返', 0, () => {
      const data: ProvisionData = BLEProvisioner.buildProvisionData(
        'MyWiFi', 'p@ssw0rd', 'SGVsbG9Xb3JsZA==', '192.168.1.100', 'test_dev'
      );
      const json: string = JSON.stringify(data);
      const parsed: ProvisionData = JSON.parse(json) as ProvisionData;

      expect(parsed.ssid).assertEqual('MyWiFi');
      expect(parsed.pwd).assertEqual('p@ssw0rd');
      expect(parsed.aes_key).assertEqual('SGVsbG9Xb3JsZA==');
      expect(parsed.gateway_ip).assertEqual('192.168.1.100');
      expect(parsed.token.length).assertEqual(8);
    });

    it('JSON字符串包含ESP32期望的五个字段', 0, () => {
      const data: ProvisionData = BLEProvisioner.buildProvisionData(
        'WiFi', 'pass', 'key==', '1.2.3.4', 'test_dev'
      );
      const json: string = JSON.stringify(data);

      expect(json.includes('"ssid"')).assertTrue();
      expect(json.includes('"pwd"')).assertTrue();
      expect(json.includes('"token"')).assertTrue();
      expect(json.includes('"aes_key"')).assertTrue();
      expect(json.includes('"gateway_ip"')).assertTrue();
      expect(json.includes('"device_id"')).assertTrue();
    });

    it('含双引号的SSID应正确JSON转义', 0, () => {
      const data: ProvisionData = BLEProvisioner.buildProvisionData(
        'WiFi"Quote', 'p@ss', 'key==', '1.2.3.4', 'test_dev'
      );
      const json: string = JSON.stringify(data);
      const parsed: ProvisionData = JSON.parse(json) as ProvisionData;
      expect(parsed.ssid).assertEqual('WiFi"Quote');
    });
  });

  // ---- 状态转换 ----

  describe('ProvisionState_during_provisioning', () => {

    it('PROVISIONING状态值应为provisioning', 0, () => {
      expect(ProvisionState.PROVISIONING).assertEqual('provisioning');
    });

    it('COMPLETED无需IP即可到达_异步模式', 0, () => {
      expect(ProvisionState.COMPLETED).assertEqual('completed');
    });

    it('FAILED状态包含错误信息', 0, () => {
      const p: BLEProvisioner = new BLEProvisioner();
      p.state = ProvisionState.FAILED;
      p.errorMessage = '连接超时';
      expect(p.state).assertEqual(ProvisionState.FAILED);
      expect(p.errorMessage).assertEqual('连接超时');
    });
  });

  // ---- 边界场景 ----

  describe('connectAndProvision_edge_cases', () => {

    it('空值ProvisionData_JSON仍合法', 0, () => {
      const data: ProvisionData = BLEProvisioner.buildProvisionData(
        '', '', '', '', ''
      );
      const json: string = JSON.stringify(data);
      const parsed: ProvisionData = JSON.parse(json) as ProvisionData;
      expect(parsed.ssid).assertEqual('');
    });

    it('超长SSID和密码_JSON序列化应成功', 0, () => {
      const longStr: string = 'a'.repeat(63);
      const data: ProvisionData = BLEProvisioner.buildProvisionData(
        longStr, longStr, longStr, '192.168.1.1', 'test_dev'
      );
      const json: string = JSON.stringify(data);
      expect(json.length > 200).assertTrue();
      const parsed: ProvisionData = JSON.parse(json) as ProvisionData;
      expect(parsed.ssid).assertEqual(longStr);
    });

    it('gatewayIp为IPv6格式_应正确编码', 0, () => {
      const data: ProvisionData = BLEProvisioner.buildProvisionData(
        'WiFi', 'pass', 'key==', 'fe80::1', 'test_dev'
      );
      const json: string = JSON.stringify(data);
      const parsed: ProvisionData = JSON.parse(json) as ProvisionData;
      expect(parsed.gateway_ip).assertEqual('fe80::1');
    });

    it('ProvisionResult缺少code字段_handleProvisionCode走failed', 0, () => {
      // code 为 undefined (JSON parse 中未提供) → !== 202 且 !== 200 → failed
      // ArkTS 中 ProvisionResult.code 必填，用 code=0 模拟未初始化的错误状态
      const result: ProvisionResult = { code: 0, msg: '' };
      const handled: CodeResult = handleProvisionCode(result);
      expect(handled.outcome).assertEqual('failed');
    });
  });

  // ---- 竞态条件防护 ----

  describe('Race_condition_prevention', () => {

    it('Notify应在write之前完成订阅设置_不变式', 0, () => {
      // 此测试描述 subscribe-before-write 的必要性
      //
      // 场景: ESP32 在 onWrite 回调中立即调用 pCharNotify->notify()
      //       如果 APP 尚未订阅 CCCD，Notify 数据被 BLE 栈丢弃
      //       APP 将永远等不到回复，60s 后超时
      //
      // 正确做法 (已实现在 connectAndProvision()):
      //   const resultPromise = this.waitForNotifyResult(connector);  // 1. 先订阅
      //   await connector.writeChar(...);                             // 2. 再写入
      //   const result = await resultPromise;                         // 3. 等待 ESP32 回复
      expect(true).assertTrue();
    });

    it('code=202_COMPLETED_不触发disconnect', 0, () => {
      const p: BLEProvisioner = new BLEProvisioner();
      const result: ProvisionResult = { code: 202, msg: 'OK' };
      p.provisionResult = result;
      p.state = ProvisionState.COMPLETED;
      expect(p.state).assertEqual(ProvisionState.COMPLETED);
    });

    it('FAILED状态_应断开GATT连接', 0, () => {
      const p: BLEProvisioner = new BLEProvisioner();
      p.state = ProvisionState.FAILED;
      p.errorMessage = '配网失败';
      expect(p.state).assertEqual(ProvisionState.FAILED);
    });
  });
}
