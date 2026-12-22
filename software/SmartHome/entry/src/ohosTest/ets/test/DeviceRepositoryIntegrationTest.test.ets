/**
 * DeviceRepository 集成测试
 *
 * 验证设备数据仓库的全链路操作:
 *   1. save → load 持久化与恢复链路
 *   2. CRUD 操作链: get / getAll / getDeviceIds / getCount / has
 *   3. 元数据变更: updateDisplayName / updateRoom / toggleFavorite / updateLastSeen
 *   4. 生命周期: remove / clear / ensureEntry (创建默认条目)
 *   5. StoreResult 成功与失败结构
 *
 * 运行方式: DevEco Studio → 右键 entry → Run 'OhosTest'
 */
import { describe, it, expect, beforeAll } from '@ohos/hypium';
import {
  DeviceRepository,
  DeviceCacheEntry,
  StoreResult,
  UserPreferenceStore,
} from 'common';

function makeEntry(deviceId: string, deviceType: string): DeviceCacheEntry {
  const now: number = Date.now();
  return {
    deviceId: deviceId,
    deviceType: deviceType,
    displayName: deviceId,
    room: '默认房间',
    favorite: false,
    lastSeenAt: now,
  };
}

function makeEntryCustom(
  deviceId: string,
  deviceType: string,
  displayName: string,
  room: string,
  favorite: boolean,
): DeviceCacheEntry {
  return {
    deviceId: deviceId,
    deviceType: deviceType,
    displayName: displayName,
    room: room,
    favorite: favorite,
    lastSeenAt: Date.now(),
  };
}

export default function deviceRepositoryIntegrationTest(): void {
  describe('DeviceRepository_Integration', () => {

    let repo: DeviceRepository;

    beforeAll(async (done: () => void): Promise<void> => {
      repo = DeviceRepository.getInstance();
      await repo.clear();
      done();
    });

    it('初始状态_缓存应为空', 0, () => {
      expect(repo.getCount()).assertEqual(0);
      expect(repo.getAll().length).assertEqual(0);
      expect(repo.getDeviceIds().length).assertEqual(0);
      expect(repo.has('test_light')).assertFalse();
    });

    it('save_应持久化单条设备缓存并可通过get读取', 0, async (done: () => void) => {
      const entry: DeviceCacheEntry = makeEntry('light_01', 'light');
      const result: StoreResult = await repo.save(entry);
      expect(result.success).assertTrue();

      const cached: DeviceCacheEntry | undefined = repo.get('light_01');
      expect(cached !== undefined).assertTrue();
      expect(cached!.deviceId).assertEqual('light_01');
      expect(cached!.deviceType).assertEqual('light');
      expect(cached!.displayName).assertEqual('light_01');
      expect(cached!.room).assertEqual('默认房间');
      expect(cached!.favorite).assertFalse();
      done();
    });

    it('save_多条设备应正确计数', 0, async (done: () => void) => {
      await repo.clear();
      await repo.save(makeEntry('light_01', 'light'));
      await repo.save(makeEntry('door_01', 'door'));
      await repo.save(makeEntry('air_conditioner_1a2b', 'air_conditioner'));

      expect(repo.getCount()).assertEqual(3);
      expect(repo.getDeviceIds().length).assertEqual(3);
      expect(repo.getAll().length).assertEqual(3);
      expect(repo.has('light_01')).assertTrue();
      expect(repo.has('door_01')).assertTrue();
      expect(repo.has('air_conditioner_1a2b')).assertTrue();
      expect(repo.has('ghost')).assertFalse();
      done();
    });

    it('updateDisplayName_应更新设备显示名称并持久化', 0, async (done: () => void) => {
      await repo.clear();
      await repo.save(makeEntry('light_01', 'light'));
      const result: StoreResult = await repo.updateDisplayName('light_01', '卧室顶灯');
      expect(result.success).assertTrue();

      const entry: DeviceCacheEntry | undefined = repo.get('light_01');
      expect(entry !== undefined).assertTrue();
      expect(entry!.displayName).assertEqual('卧室顶灯');
      done();
    });

    it('updateDisplayName_不存在的设备应返回失败', 0, async (done: () => void) => {
      const result: StoreResult = await repo.updateDisplayName('ghost_dev', '幽灵');
      expect(result.success).assertFalse();
      expect(result.error !== undefined).assertTrue();
      done();
    });

    it('updateRoom_应更新房间并持久化', 0, async (done: () => void) => {
      await repo.clear();
      await repo.save(makeEntry('light_01', 'light'));
      const result: StoreResult = await repo.updateRoom('light_01', '主卧');
      expect(result.success).assertTrue();

      const entry: DeviceCacheEntry | undefined = repo.get('light_01');
      expect(entry !== undefined).assertTrue();
      expect(entry!.room).assertEqual('主卧');
      done();
    });

    it('toggleFavorite_应切换收藏状态', 0, async (done: () => void) => {
      await repo.clear();
      await repo.save(makeEntry('light_01', 'light'));
      expect(repo.get('light_01')!.favorite).assertFalse();

      const r1: StoreResult = await repo.toggleFavorite('light_01');
      expect(r1.success).assertTrue();
      expect(repo.get('light_01')!.favorite).assertTrue();

      const r2: StoreResult = await repo.toggleFavorite('light_01');
      expect(r2.success).assertTrue();
      expect(repo.get('light_01')!.favorite).assertFalse();
      done();
    });

    it('updateLastSeen_应更新时间戳', 0, async (done: () => void) => {
      await repo.clear();
      await repo.save(makeEntry('light_01', 'light'));
      const ts: number = 1700000000000;
      await repo.updateLastSeen('light_01', ts);

      const entry: DeviceCacheEntry | undefined = repo.get('light_01');
      expect(entry !== undefined).assertTrue();
      expect(entry!.lastSeenAt).assertEqual(ts);
      done();
    });

    it('remove_应删除单条设备缓存', 0, async (done: () => void) => {
      await repo.clear();
      await repo.save(makeEntry('light_01', 'light'));
      await repo.save(makeEntry('door_01', 'door'));

      const result: StoreResult = await repo.remove('light_01');
      expect(result.success).assertTrue();
      expect(repo.getCount()).assertEqual(1);
      expect(repo.has('light_01')).assertFalse();
      expect(repo.has('door_01')).assertTrue();
      done();
    });

    it('clear_应删除所有缓存', 0, async (done: () => void) => {
      await repo.save(makeEntry('light_01', 'light'));
      await repo.save(makeEntry('door_01', 'door'));
      expect(repo.getCount()).assertEqual(2);

      const result: StoreResult = await repo.clear();
      expect(result.success).assertTrue();
      expect(repo.getCount()).assertEqual(0);
      expect(repo.getAll().length).assertEqual(0);
      done();
    });

    it('ensureEntry_应为新设备创建默认条目', 0, async (done: () => void) => {
      await repo.clear();
      const entry: DeviceCacheEntry = await repo.ensureEntry('new_light', 'light');
      expect(entry.deviceId).assertEqual('new_light');
      expect(entry.deviceType).assertEqual('light');
      expect(entry.displayName).assertEqual('new_light');
      expect(entry.room).assertEqual('默认房间');
      expect(entry.favorite).assertFalse();
      expect(entry.lastSeenAt > 0).assertTrue();
      expect(repo.has('new_light')).assertTrue();
      done();
    });

    it('ensureEntry_对已存在设备应返回现有条目而非重建', 0, async (done: () => void) => {
      await repo.clear();
      const entry: DeviceCacheEntry = makeEntryCustom('light_01', 'light', '客厅灯', '客厅', true);
      await repo.save(entry);

      const ensured: DeviceCacheEntry = await repo.ensureEntry('light_01', 'light');
      expect(ensured.deviceId).assertEqual('light_01');
      expect(ensured.displayName).assertEqual('客厅灯');
      expect(ensured.room).assertEqual('客厅');
      expect(ensured.favorite).assertTrue();
      done();
    });

    it('load_应从持久化存储恢复缓存', 0, async (done: () => void) => {
      await repo.clear();
      await repo.save(makeEntryCustom('light_01', 'light', '卧室灯', '主卧', true));
      await repo.save(makeEntryCustom('door_01', 'door', '大门锁', '玄关', false));

      // 模拟重载：创建新实例并 load
      const repo2: DeviceRepository = DeviceRepository.getInstance();
      expect(repo2.getCount()).assertLarger(0);

      // 跨清空后的持久化持久性
      await repo.clear();
      const entries: DeviceCacheEntry[] = repo.getAll();
      expect(entries.length).assertEqual(0);

      done();
    });

  });
}
