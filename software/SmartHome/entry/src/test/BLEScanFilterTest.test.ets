/**
 * BLEScanner 广播名前缀过滤纯逻辑单元测试
 *
 * 验证"去掉 ScanFilter.name 精确匹配、改为 null 全扫描 + startsWith 前缀筛选"的策略:
 *   1. SCAN_NAME_PREFIX 常量值
 *   2. startsWith 前缀匹配 — 命中场景
 *   3. startsWith 前缀匹配 — 未命中场景（其他厂商设备）
 *   4. 空 deviceName / 无广播名的设备
 *   5. 边界：前缀相同但无后续字符（恰好 'SmartHome_'）
 *   6. 大小写敏感性
 *   7. 后缀提取 extractMacFromName 不受影响
 *   8. 模拟 BLEDeviceFind 回调中的过滤逻辑（不依赖平台 API）
 *
 * 注: ble.startBLEScan(null) 的实际行为需在真实设备上验证集成测试。
 *
 * 运行方式: DevEco Studio → 右键 entry/src/test → Run
 */
import { describe, it, expect } from '@ohos/hypium';
import { BLEScanner, ScanResult, BLEProvisioner } from 'common';

/** 与 BLEScanner 内部 SCAN_NAME_PREFIX 一致 */
const SCAN_NAME_PREFIX: string = 'SmartHome_';

/** 模拟 BLEDeviceFind 回调中一个设备数据的结构 */
interface MockBLEScanResult {
  deviceId: string;
  deviceName: string;
  rssi: number;
}

/**
 * 模拟 BLEDeviceFind 回调中的过滤逻辑（与 BLEScanner 中的完全一致）
 * 返回通过 startsWith 过滤的 ScanResult，未通过返回 null
 */
function filterByPrefix(raw: MockBLEScanResult): ScanResult | null {
  const deviceName: string = raw.deviceName || '';
  if (deviceName.startsWith(SCAN_NAME_PREFIX)) {
    return {
      deviceId: raw.deviceId,
      deviceName: deviceName,
      rssi: raw.rssi,
      macAddress: BLEScanner.extractMacFromName(deviceName),
    };
  }
  return null;
}

export default function bleScanFilterTest(): void {
  describe('BLEScanFilter_PrefixMatch', () => {

    // ---- SCAN_NAME_PREFIX 常量 ----

    it('SCAN_NAME_PREFIX应为SmartHome_', 0, () => {
      expect(SCAN_NAME_PREFIX).assertEqual('SmartHome_');
      expect(SCAN_NAME_PREFIX.length).assertEqual(10);
    });

    // ---- startsWith 命中 ----

    it('SmartHome_AC_5020_应命中前缀过滤', 0, () => {
      const deviceName: string = 'SmartHome_AC_5020';
      expect(deviceName.startsWith(SCAN_NAME_PREFIX)).assertTrue();
    });

    it('SmartHome_Light_0A2B_应命中前缀过滤', 0, () => {
      const deviceName: string = 'SmartHome_Light_0A2B';
      expect(deviceName.startsWith(SCAN_NAME_PREFIX)).assertTrue();
    });

    it('SmartHome_Door_FF01_应命中前缀过滤', 0, () => {
      const deviceName: string = 'SmartHome_Door_FF01';
      expect(deviceName.startsWith(SCAN_NAME_PREFIX)).assertTrue();
    });

    it('SmartHome_TH_3C4D_应命中前缀过滤', 0, () => {
      const deviceName: string = 'SmartHome_TH_3C4D';
      expect(deviceName.startsWith(SCAN_NAME_PREFIX)).assertTrue();
    });

    it('SmartHome_任意后缀_均应命中前缀过滤', 0, () => {
      expect('SmartHome_Robot_1234'.startsWith(SCAN_NAME_PREFIX)).assertTrue();
      expect('SmartHome_Unknown_ABCD'.startsWith(SCAN_NAME_PREFIX)).assertTrue();
      expect('SmartHome_X'.startsWith(SCAN_NAME_PREFIX)).assertTrue();
    });

    // ---- startsWith 未命中 ----

    it('其他厂商设备_不应命中前缀过滤', 0, () => {
      // 模拟其他厂商的 BLE 广播：小米手环、华为手表等
      expect('MiBand_4'.startsWith(SCAN_NAME_PREFIX)).assertFalse();
      expect('HUAWEI_WATCH_GT'.startsWith(SCAN_NAME_PREFIX)).assertFalse();
      expect('AirPods_Pro'.startsWith(SCAN_NAME_PREFIX)).assertFalse();
      expect('SmartHome'.startsWith(SCAN_NAME_PREFIX)).assertFalse(); // 缺少末尾下划线
    });

    it('SmartHome_与其他前缀仅部分相似_不应误判', 0, () => {
      expect('SmartHouse_Light'.startsWith(SCAN_NAME_PREFIX)).assertFalse();
      expect('Smart_HOME_AC'.startsWith(SCAN_NAME_PREFIX)).assertFalse();
      expect('Smart Home_5020'.startsWith(SCAN_NAME_PREFIX)).assertFalse();
    });

    it('完全无关的设备名不应匹配', 0, () => {
      expect('ESP32_BLE_Test'.startsWith(SCAN_NAME_PREFIX)).assertFalse();
      expect(''.startsWith(SCAN_NAME_PREFIX)).assertFalse();
    });

    // ---- 空设备名 ----

    it('空deviceName应返回null', 0, () => {
      const result: ScanResult | null = filterByPrefix({
        deviceId: 'AA:BB:CC:DD:EE:FF',
        deviceName: '',
        rssi: -50,
      });
      expect(result === null).assertTrue();
    });

    // ---- 边界：恰好为前缀 ----

    it('deviceName恰好等于SmartHome_应命中', 0, () => {
      // 广播名恰好就是 "SmartHome_"（极端情况）
      expect('SmartHome_'.startsWith(SCAN_NAME_PREFIX)).assertTrue();
      const result: ScanResult | null = filterByPrefix({
        deviceId: 'abc',
        deviceName: 'SmartHome_',
        rssi: -60,
      });
      expect(result !== null).assertTrue();
      if (result) {
        expect(result.deviceName).assertEqual('SmartHome_');
        // MAC 后缀提取：'SmartHome_' split('_') → ['SmartHome', ''] → ''
        expect(result.macAddress).assertEqual('');
      }
    });

    // ---- 大小写 ----

    it('startsWith是大小写敏感的', 0, () => {
      expect('smarthome_ac_5020'.startsWith(SCAN_NAME_PREFIX)).assertFalse();
      expect('SMARTHOME_AC_5020'.startsWith(SCAN_NAME_PREFIX)).assertFalse();
      expect('smarTHome_AC_5020'.startsWith(SCAN_NAME_PREFIX)).assertFalse();
    });

    it('大小写不匹配时_ESP32广播名必须严格大写前缀', 0, () => {
      // ESP32 代码生成的是 SmartHome_AC_5020（大写 S/H）
      // 如果设备端代码错误生成了小写前缀，APP 应该扫不到
      const esp32Correct: string = 'SmartHome_AC_5020';
      const esp32Wrong: string = 'smarthome_ac_5020';
      expect(esp32Correct.startsWith(SCAN_NAME_PREFIX)).assertTrue();
      expect(esp32Wrong.startsWith(SCAN_NAME_PREFIX)).assertFalse();
    });

    // ---- extractMacFromName 不受影响 ----

    it('extractMacFromName_过滤策略改变后仍然正常', 0, () => {
      // 全扫描策略下，只有 startsWith 通过的才会调用 extractMacFromName
      // 验证提取逻辑未受影响
      expect(BLEScanner.extractMacFromName('SmartHome_AC_5020')).assertEqual('5020');
      expect(BLEScanner.extractMacFromName('SmartHome_Light_0A2B')).assertEqual('0A2B');
      expect(BLEScanner.extractMacFromName('SmartHome_Door_FF01')).assertEqual('FF01');
      expect(BLEScanner.extractMacFromName('SmartHome_TH_3C4D')).assertEqual('3C4D');
    });

    // ---- 模拟 BLEDeviceFind 过滤流程 ----

    it('模拟扫描_仅SmartHome_设备通过过滤', 0, () => {
      // 模拟一次 BLEDeviceFind 回调：收到 4 个不同的 BLE 广播
      const rawResults: MockBLEScanResult[] = [
        { deviceId: '1', deviceName: 'SmartHome_AC_5020', rssi: -45 },
        { deviceId: '2', deviceName: 'MiBand_4', rssi: -55 },
        { deviceId: '3', deviceName: 'HUAWEI_WATCH', rssi: -50 },
        { deviceId: '4', deviceName: 'SmartHome_Light_0A2B', rssi: -60 },
      ];

      const filtered: ScanResult[] = [];
      for (const raw of rawResults) {
        const r: ScanResult | null = filterByPrefix(raw);
        if (r !== null) {
          filtered.push(r);
        }
      }

      // 只有 2 个 SmartHome_ 设备通过
      expect(filtered.length).assertEqual(2);
      expect(filtered[0].deviceName).assertEqual('SmartHome_AC_5020');
      expect(filtered[1].deviceName).assertEqual('SmartHome_Light_0A2B');
    });

    it('模拟扫描_无SmartHome_设备时返回空列表', 0, () => {
      const rawResults: MockBLEScanResult[] = [
        { deviceId: '1', deviceName: 'TV_Bedroom', rssi: -50 },
        { deviceId: '2', deviceName: 'Speaker_Living', rssi: -55 },
      ];

      const filtered: ScanResult[] = [];
      for (const raw of rawResults) {
        const r: ScanResult | null = filterByPrefix(raw);
        if (r !== null) {
          filtered.push(r);
        }
      }

      expect(filtered.length).assertEqual(0);
    });

    // ---- ScanFilter 为 null 的语义验证 ----

    it('startBLEScan传null时_所有设备进入回调_由startsWith筛选', 0, () => {
      // 验证设计意图：
      // ble.startBLEScan(null, options) → 不过滤任何设备
      // BLEDeviceFind 回调收到全量数据 → 代码 startsWith 过滤
      // 这个测试验证纯逻辑语义，不依赖平台 API

      // 模拟 null filter 下的扫描——即所有设备都进入回调
      const allDevices: MockBLEScanResult[] = [
        { deviceId: 'd1', deviceName: 'SmartHome_AC_5020', rssi: -45 },
        { deviceId: 'd2', deviceName: '', rssi: -80 },
        { deviceId: 'd3', deviceName: 'Random_BLE_Device', rssi: -70 },
        { deviceId: 'd4', deviceName: 'SmartHome_Door_FF01', rssi: -55 },
      ];

      // 模拟通过 startsWith 过滤
      const smartHomeDevices: ScanResult[] = [];
      for (const d of allDevices) {
        const name: string = d.deviceName || '';
        if (name.startsWith(SCAN_NAME_PREFIX)) {
          smartHomeDevices.push({
            deviceId: d.deviceId,
            deviceName: name,
            rssi: d.rssi,
            macAddress: BLEScanner.extractMacFromName(name),
          });
        }
      }

      expect(smartHomeDevices.length).assertEqual(2);
      expect(smartHomeDevices[0].deviceName).assertEqual('SmartHome_AC_5020');
      expect(smartHomeDevices[1].deviceName).assertEqual('SmartHome_Door_FF01');
    });

    // ---- parseDeviceType + 前缀联合验证 ----

    it('过滤通过的设备_parseDeviceType应能正确识别类型', 0, () => {
      // 通过 startsWith 过滤 + parseDeviceType 提取类型是 DeviceScanPage 用到的链路
      const deviceName: string = 'SmartHome_AC_5020';
      const passesFilter: boolean = deviceName.startsWith(SCAN_NAME_PREFIX);
      expect(passesFilter).assertTrue();

      const deviceType: string = BLEProvisioner.parseDeviceType(deviceName);
      expect(deviceType).assertEqual('air_conditioner');
    });

  });
}
