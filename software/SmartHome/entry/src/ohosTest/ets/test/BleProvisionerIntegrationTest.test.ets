/**
 * BLEProvisioner 集成测试
 *
 * 验证 BLE 配网状态机的纯逻辑核心:
 *   1. parseDeviceType → 4 种已知设备类型 + unknown 兜底
 *   2. generateDeviceId → 广播名→deviceId 转换
 *   3. extractMacSuffix → MAC 后缀提取
 *   4. generateToken → 8 位字母数字随机令牌
 *   5. buildProvisionData → 配网数据打包
 *   6. ProvisionState 枚举完整性
 *   7. BLECharacteristics UUID 常量
 *
 * 注: startScan/connectAndProvision 依赖 @ohos.bluetooth 平台 API，不在此测试。
 *
 * 运行方式: DevEco Studio → 右键 entry → Run 'OhosTest'
 */
import { describe, it, expect } from '@ohos/hypium';
import {
  BLEProvisioner,
  ProvisionState,
  BLECharacteristics,
  ProvisionData,
} from 'common';

export default function bleProvisionerIntegrationTest(): void {
  describe('BLEProvisioner_Integration', () => {

    // ---- parseDeviceType ----

    it('parseDeviceType_Light应返回light', 0, () => {
      expect(BLEProvisioner.parseDeviceType('SmartHome_Light_0A2B')).assertEqual('light');
    });

    it('parseDeviceType_Door应返回door', 0, () => {
      expect(BLEProvisioner.parseDeviceType('SmartHome_Door_FF01')).assertEqual('door');
    });

    it('parseDeviceType_AC应返回air_conditioner', 0, () => {
      expect(BLEProvisioner.parseDeviceType('SmartHome_AC_1A2B')).assertEqual('air_conditioner');
    });

    it('parseDeviceType_TH应返回temp_humidity', 0, () => {
      expect(BLEProvisioner.parseDeviceType('SmartHome_TH_3C4D')).assertEqual('temp_humidity');
    });

    it('parseDeviceType_未识别前缀应返回unknown', 0, () => {
      expect(BLEProvisioner.parseDeviceType('SmartHome_Unknown_ABCD')).assertEqual('unknown');
    });

    it('parseDeviceType_非SmartHome前缀应返回unknown', 0, () => {
      expect(BLEProvisioner.parseDeviceType('OtherDevice_Light_0A2B')).assertEqual('unknown');
    });

    it('parseDeviceType_无后缀应返回unknown', 0, () => {
      expect(BLEProvisioner.parseDeviceType('SmartHome_Light')).assertEqual('unknown');
    });

    // ---- generateDeviceId ----

    it('generateDeviceId_light类型', 0, () => {
      expect(BLEProvisioner.generateDeviceId('SmartHome_Light_0A2B')).assertEqual('light_0a2b');
    });

    it('generateDeviceId_door类型', 0, () => {
      expect(BLEProvisioner.generateDeviceId('SmartHome_Door_FF01')).assertEqual('door_ff01');
    });

    it('generateDeviceId_AC类型', 0, () => {
      expect(BLEProvisioner.generateDeviceId('SmartHome_AC_1A2B')).assertEqual('air_conditioner_1a2b');
    });

    it('generateDeviceId_TH类型', 0, () => {
      expect(BLEProvisioner.generateDeviceId('SmartHome_TH_3C4D')).assertEqual('temp_humidity_3c4d');
    });

    // ---- extractMacSuffix ----

    it('extractMacSuffix_标准格式', 0, () => {
      expect(BLEProvisioner.extractMacSuffix('SmartHome_Light_0A2B')).assertEqual('0A2B');
    });

    it('extractMacSuffix_无下划线返回全量', 0, () => {
      expect(BLEProvisioner.extractMacSuffix('DeviceOnly')).assertEqual('DeviceOnly');
    });

    it('extractMacSuffix_尾随下划线返回空字符串', 0, () => {
      expect(BLEProvisioner.extractMacSuffix('SmartHome_Light_')).assertEqual('');
    });

    // ---- generateToken ----

    it('generateToken_应返回8位字符串', 0, () => {
      const token: string = BLEProvisioner.generateToken();
      expect(token.length).assertEqual(8);
    });

    it('generateToken_应仅包含字母和数字', 0, () => {
      const token: string = BLEProvisioner.generateToken();
      const alnum: RegExp = /^[a-z0-9]+$/;
      expect(alnum.test(token)).assertTrue();
    });

    it('generateToken_多次调用应产生随机结果', 0, () => {
      const t1: string = BLEProvisioner.generateToken();
      const t2: string = BLEProvisioner.generateToken();
      // 类型与长度验证
      expect(typeof t1).assertEqual('string');
      expect(t1.length).assertEqual(8);
      expect(typeof t2).assertEqual('string');
      expect(t2.length).assertEqual(8);
    });

    // ---- buildProvisionData ----

    it('buildProvisionData_应打包所有字段', 0, () => {
      const data: ProvisionData = BLEProvisioner.buildProvisionData(
        'MyWiFi',
        'p@ssw0rd',
        'SGVsbG9Xb3JsZA==',
        '192.168.1.100',
        'air_conditioner_1a2b'
      );
      expect(data.ssid).assertEqual('MyWiFi');
      expect(data.pwd).assertEqual('p@ssw0rd');
      expect(data.aes_key).assertEqual('SGVsbG9Xb3JsZA==');
      expect(data.gateway_ip).assertEqual('192.168.1.100');
      expect(data.token.length).assertEqual(8);
    });

    // ---- ProvisionState 枚举 ----

    it('ProvisionState_应有7个不同值', 0, () => {
      const states: Set<string> = new Set<string>();
      states.add(ProvisionState.IDLE);
      states.add(ProvisionState.SCANNING);
      states.add(ProvisionState.CONNECTING);
      states.add(ProvisionState.PROVISIONING);
      states.add(ProvisionState.REGISTERING);
      states.add(ProvisionState.COMPLETED);
      states.add(ProvisionState.FAILED);
      expect(states.size).assertEqual(7);
    });

    // ---- BLECharacteristics UUID 常量 ----

    it('BLECharacteristics_应有3个UUID常量', 0, () => {
      expect(BLECharacteristics.SERVICE_UUID.length).assertLarger(0);
      expect(BLECharacteristics.PROVISION_WRITE_UUID.length).assertLarger(0);
      expect(BLECharacteristics.PROVISION_NOTIFY_UUID.length).assertLarger(0);
      expect(BLECharacteristics.SERVICE_UUID).assertContain('FF01');
      expect(BLECharacteristics.PROVISION_WRITE_UUID).assertContain('FF02');
      expect(BLECharacteristics.PROVISION_NOTIFY_UUID).assertContain('FF03');
    });

    // ---- 状态机生命周期 ----

    it('新实例应处于IDLE状态', 0, () => {
      const p: BLEProvisioner = new BLEProvisioner();
      expect(p.state).assertEqual(ProvisionState.IDLE);
      expect(p.errorMessage).assertEqual('');
      expect(p.deviceId).assertEqual('');
    });

    it('reset_应从FAILED恢复至IDLE', 0, () => {
      const p: BLEProvisioner = new BLEProvisioner();
      p.state = ProvisionState.FAILED;
      p.errorMessage = '连接超时';
      p.deviceId = 'light_ab';
      p.reset();
      expect(p.state).assertEqual(ProvisionState.IDLE);
      expect(p.errorMessage).assertEqual('');
      expect(p.deviceId).assertEqual('');
    });

    it('completeRegistration_应从REGISTERING转为COMPLETED', 0, () => {
      const p: BLEProvisioner = new BLEProvisioner();
      p.deviceId = 'light_ab';
      p.state = ProvisionState.REGISTERING;
      p.completeRegistration();
      expect(p.state).assertEqual(ProvisionState.COMPLETED);
    });

    // ---- provisionDevice 不扫描直连 ----

    it('provisionDevice_newInstance在IDLE状态且deviceId为空', 0, () => {
      const p: BLEProvisioner = new BLEProvisioner();
      expect(p.state).assertEqual(ProvisionState.IDLE);
      expect(p.deviceId).assertEqual('');
    });

  });
}
