/**
 * DeviceScanPage onDeviceFound 去重逻辑单元测试
 *
 * 验证 DeviceScanPage.beginScan() 中 onDeviceFound 回调的按 deviceId 去重行为:
 *   1. 首次发现设备 → 追加到列表
 *   2. 同一 deviceId 再次出现 → 替换而非追加（保持列表数量不变）
 *   3. 不同 deviceId → 各自独立追加
 *   4. 替换后 RSSI 被更新为新值
 *   5. 替换后 deviceName 被更新（设备可能改名）
 *   6. 空列表 + 首次发现 → 列表长度为 1
 *   7. 模拟真实扫描：同一设备 3 次回调 → 始终只有 1 条
 *
 * 注: @State 触发机制（[...this.devices]）属于框架行为，不在此测试。
 *
 * 运行方式: DevEco Studio → 右键 entry/src/test → Run
 */
import { describe, it, expect } from '@ohos/hypium';
import { ScanResult } from 'common';
import { BLEScanner } from 'common';

function makeScanResult(name: string, id: string, rssi: number): ScanResult {
  return {
    deviceId: id,
    deviceName: name,
    rssi: rssi,
    macAddress: BLEScanner.extractMacFromName(name),
  };
}

/**
 * 模拟 DeviceScanPage.onDeviceFound 的去重逻辑
 * 与 DeviceScanPage.ets:130-139 完全一致
 */
function upsertDevice(list: ScanResult[], device: ScanResult): ScanResult[] {
  const idx: number = list.findIndex((d: ScanResult) => d.deviceId === device.deviceId);
  if (idx >= 0) {
    list[idx] = device;
    // 触发 @State 更新（模拟）
    return [...list];
  } else {
    list.push(device);
    return list;
  }
}

export default function deviceScanDedupTest(): void {
  describe('DeviceScanPage_OnDeviceFound_Dedup', () => {

    // ---- 首次添加 ----

    it('首次发现设备_应追加到列表', 0, () => {
      let list: ScanResult[] = [];
      const device: ScanResult = makeScanResult('SmartHome_AC_5020', 'AA:BB:CC:DD:50:20', -45);

      list = upsertDevice(list, device);

      expect(list.length).assertEqual(1);
      expect(list[0].deviceId).assertEqual('AA:BB:CC:DD:50:20');
      expect(list[0].deviceName).assertEqual('SmartHome_AC_5020');
      expect(list[0].rssi).assertEqual(-45);
    });

    it('多个不同设备_应各自独立追加', 0, () => {
      let list: ScanResult[] = [];
      const ac: ScanResult = makeScanResult('SmartHome_AC_5020', 'ac_id', -45);
      const light: ScanResult = makeScanResult('SmartHome_Light_0A2B', 'light_id', -55);
      const door: ScanResult = makeScanResult('SmartHome_Door_FF01', 'door_id', -60);

      list = upsertDevice(list, ac);
      list = upsertDevice(list, light);
      list = upsertDevice(list, door);

      expect(list.length).assertEqual(3);
      expect(list[0].deviceId).assertEqual('ac_id');
      expect(list[1].deviceId).assertEqual('light_id');
      expect(list[2].deviceId).assertEqual('door_id');
    });

    // ---- 重复设备去重 ----

    it('同一deviceId第二次出现_RSSI更高_应替换且列表长度不变', 0, () => {
      let list: ScanResult[] = [];

      // 第一次：RSSI=-60
      const first: ScanResult = makeScanResult('SmartHome_AC_5020', 'ac_id', -60);
      list = upsertDevice(list, first);
      expect(list.length).assertEqual(1);
      expect(list[0].rssi).assertEqual(-60);

      // 第二次：同一设备，RSSI=-45（更强），应替换
      const second: ScanResult = makeScanResult('SmartHome_AC_5020', 'ac_id', -45);
      list = upsertDevice(list, second);
      expect(list.length).assertEqual(1);
      expect(list[0].rssi).assertEqual(-45);
    });

    it('同一deviceId多次出现_始终保持数量为1', 0, () => {
      let list: ScanResult[] = [];

      for (let i = 0; i < 5; i++) {
        const device: ScanResult = makeScanResult(
          'SmartHome_AC_5020',
          'ac_id',
          -50 + i
        );
        list = upsertDevice(list, device);
      }

      expect(list.length).assertEqual(1);
      // 最后一条覆盖了之前所有
      expect(list[0].rssi).assertEqual(-46);
    });

    it('同一deviceId_deviceName改变_应更新为新名称', 0, () => {
      let list: ScanResult[] = [];

      // 设备可能因固件更新等原因改名（不太常见但应覆盖）
      const oldName: ScanResult = makeScanResult('SmartHome_AC_5020', 'ac_id', -50);
      list = upsertDevice(list, oldName);
      expect(list[0].deviceName).assertEqual('SmartHome_AC_5020');

      const newName: ScanResult = makeScanResult('SmartHome_AC_5020_v2', 'ac_id', -48);
      list = upsertDevice(list, newName);
      expect(list.length).assertEqual(1);
      expect(list[0].deviceName).assertEqual('SmartHome_AC_5020_v2');
    });

    // ---- 混合场景 ----

    it('混合场景_新设备追加_已有设备替换_互不干扰', 0, () => {
      let list: ScanResult[] = [];

      // 添加 AC
      list = upsertDevice(list, makeScanResult('SmartHome_AC_5020', 'ac_id', -50));
      // 添加 Light
      list = upsertDevice(list, makeScanResult('SmartHome_Light_0A2B', 'light_id', -55));
      // AC 再次出现，RSSI 更强
      list = upsertDevice(list, makeScanResult('SmartHome_AC_5020', 'ac_id', -40));
      // 添加 Door
      list = upsertDevice(list, makeScanResult('SmartHome_Door_FF01', 'door_id', -60));
      // Light 再次出现
      list = upsertDevice(list, makeScanResult('SmartHome_Light_0A2B', 'light_id', -50));

      expect(list.length).assertEqual(3);
      // AC 被更新为 RSSI=-40
      expect(list[0].rssi).assertEqual(-40);
      // Light 被更新为 RSSI=-50
      expect(list[1].rssi).assertEqual(-50);
      // Door 保持 RSSI=-60
      expect(list[2].rssi).assertEqual(-60);
    });

    // ---- 索引正确性 ----

    it('替换已有设备_其他设备位置不变', 0, () => {
      let list: ScanResult[] = [];

      list = upsertDevice(list, makeScanResult('SmartHome_AC_5020', 'ac_id', -50));
      list = upsertDevice(list, makeScanResult('SmartHome_Light_0A2B', 'light_id', -55));
      list = upsertDevice(list, makeScanResult('SmartHome_Door_FF01', 'door_id', -60));

      // AC（位置0）再次出现 → 替换位置0，Light 和 Door 不动
      list = upsertDevice(list, makeScanResult('SmartHome_AC_5020', 'ac_id', -40));

      expect(list.length).assertEqual(3);
      expect(list[0].deviceId).assertEqual('ac_id');
      expect(list[1].deviceId).assertEqual('light_id');
      expect(list[2].deviceId).assertEqual('door_id');
    });

    // ---- 边界 ----

    it('空列表_findIndex返回-1_走追加路径', 0, () => {
      const list: ScanResult[] = [];
      const idx: number = list.findIndex((d: ScanResult) => d.deviceId === 'abc');
      expect(idx).assertEqual(-1);
    });

    it('列表已有1个设备_RSSI不变时_仍触发替换', 0, () => {
      let list: ScanResult[] = [];
      list = upsertDevice(list, makeScanResult('SmartHome_AC_5020', 'ac_id', -50));
      // 相同 RSSI 再次出现（replace 而非 skip）
      list = upsertDevice(list, makeScanResult('SmartHome_AC_5020', 'ac_id', -50));

      expect(list.length).assertEqual(1);
    });

    // ---- deviceId 精确匹配 ----

    it('deviceId不同_即使其他字段相同_也应追加为新设备', 0, () => {
      let list: ScanResult[] = [];

      list = upsertDevice(list, makeScanResult('SmartHome_AC_5020', 'id_001', -50));
      // 不同 deviceId，相同 deviceName — 理论上不应该出现，但如果发生了，各算一个
      list = upsertDevice(list, makeScanResult('SmartHome_AC_5020', 'id_002', -50));

      expect(list.length).assertEqual(2);
      expect(list[0].deviceId).assertEqual('id_001');
      expect(list[1].deviceId).assertEqual('id_002');
    });

  });
}
