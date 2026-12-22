/**
 * DeviceRepository 扩展测试 — syncFromGateway 网关设备同步
 *
 * 验证设备仓库的网关同步功能:
 *   1. syncFromGateway 新增设备（网关切有、本地无 → 创建条目）
 *   2. syncFromGateway 合并已有设备（保留 displayName/room 等用户自定义字段）
 *   3. syncFromGateway 更新 lastSeenAt 时间戳
 *   4. ensureEntry 幂等性（已存在不覆盖，不存在则创建）
 *
 * 运行方式: DevEco Studio → 右键 entry → Run 'OhosTest'
 */
import { describe, it, expect, beforeAll } from '@ohos/hypium';
import {
  DeviceRepository,
  DeviceCacheEntry,
  DeviceInfo,
  StoreResult,
} from 'common';

function makeDeviceInfo(
  deviceId: string,
  deviceType: string,
  online: boolean,
): DeviceInfo {
  return {
    deviceId: deviceId,
    deviceType: deviceType,
    online: online,
    lastUpdateTime: Date.now(),
    state: {},
  };
}

export default function deviceRepositorySyncTest(): void {
  describe('DeviceRepository_Sync', () => {

    let repo: DeviceRepository;

    beforeAll(async (done: () => void): Promise<void> => {
      repo = DeviceRepository.getInstance();
      await repo.clear();
      done();
    });

    /**
     * syncFromGateway: 网关切有设备、本地无 → 创建默认条目
     */
    it('should_create_entries_for_new_gateway_devices', 0, async (done: () => void) => {
      await repo.clear();

      const devices: DeviceInfo[] = [
        makeDeviceInfo('light_01', 'light', true),
        makeDeviceInfo('door_01', 'door', false),
      ];
      repo.syncFromGateway(devices);

      const all = repo.getAll();
      expect(all.length).assertEqual(2);

      const light = repo.get('light_01');
      expect(light !== undefined).assertTrue();
      if (light) {
        expect(light.deviceType).assertEqual('light');
        expect(light.displayName).assertEqual('light_01');
        expect(light.room).assertEqual('默认房间');
      }

      const door = repo.get('door_01');
      expect(door !== undefined).assertTrue();
      if (door) {
        expect(door.deviceType).assertEqual('door');
      }

      done();
    });

    /**
     * syncFromGateway: 网关设备已存在于本地 → 保留用户自定义字段
     */
    it('should_preserve_custom_fields_on_existing_device_sync', 0, async (done: () => void) => {
      await repo.clear();

      // 先手动保存一个带自定义名称和房间的设备
      await repo.save({
        deviceId: 'light_01',
        deviceType: 'light',
        displayName: '客厅主灯',
        room: '客厅',
        favorite: true,
        lastSeenAt: Date.now() - 3600000,
      });

      // 网关同步时返回同一设备（displayName 和 room 不在 DeviceInfo 中）
      const devices: DeviceInfo[] = [
        makeDeviceInfo('light_01', 'light', true),
      ];
      repo.syncFromGateway(devices);

      const entry = repo.get('light_01');
      expect(entry !== undefined).assertTrue();
      if (entry) {
        expect(entry.displayName).assertEqual('客厅主灯');
        expect(entry.room).assertEqual('客厅');
        expect(entry.favorite).assertTrue();
      }

      done();
    });

    /**
     * ensureEntry: 不存在的设备 → 创建默认条目
     */
    it('should_create_default_entry_for_new_device', 0, async (done: () => void) => {
      await repo.clear();

      const entry = await repo.ensureEntry('temp_humidity_01', 'temp_humidity');

      expect(entry.deviceId).assertEqual('temp_humidity_01');
      expect(entry.deviceType).assertEqual('temp_humidity');
      expect(entry.displayName).assertEqual('temp_humidity_01');
      expect(entry.room).assertEqual('默认房间');
      expect(entry.favorite).assertFalse();

      expect(repo.has('temp_humidity_01')).assertTrue();

      done();
    });

    /**
     * ensureEntry: 已存在的设备 → 返回已有条目，不覆盖
     */
    it('should_return_existing_entry_on_ensureEntry_idempotent', 0, async (done: () => void) => {
      await repo.clear();

      // 先创建
      const first = await repo.ensureEntry('ac_01', 'air_conditioner');

      // 修改自定义字段
      await repo.updateDisplayName('ac_01', '卧室空调');

      // 再次 ensureEntry
      const second = await repo.ensureEntry('ac_01', 'air_conditioner');

      expect(second.displayName).assertEqual('卧室空调');
      expect(second.deviceType).assertEqual('air_conditioner');

      done();
    });

    /**
     * syncFromGateway: 空设备列表不抛异常
     */
    it('should_handle_empty_device_list_gracefully', 0, () => {
      repo.syncFromGateway([]);
      // 不抛异常即可
      expect(true).assertTrue();
    });

    /**
     * syncFromGateway: 更新已存在设备的 lastSeenAt
     */
    it('should_update_lastSeenAt_on_sync', 0, async (done: () => void) => {
      await repo.clear();

      const oldTime = Date.now() - 7200000;
      await repo.save({
        deviceId: 'light_02',
        deviceType: 'light',
        displayName: 'light_02',
        room: '默认房间',
        favorite: false,
        lastSeenAt: oldTime,
      });

      const newTime = Date.now();
      const deviceInfo = makeDeviceInfo('light_02', 'light', true);
      deviceInfo.lastUpdateTime = newTime;
      const devices: DeviceInfo[] = [deviceInfo];
      repo.syncFromGateway(devices);

      const entry = repo.get('light_02');
      expect(entry !== undefined).assertTrue();
      if (entry) {
        expect(entry.lastSeenAt >= newTime).assertTrue();
      }

      done();
    });

  });
}
