/**
 * DeviceViewModel 删除同步测试
 *
 * 验证 DeviceRepository 的 isDeleted() 黑名单机制:
 *   1. remove() 后将 deviceId 加入 deletedIds（isDeleted === true）
 *   2. restoreDeleted() 后 isDeleted === false
 *   3. clear() 清空所有记录
 *   4. save 后 has === true, isDeleted === false
 *
 * 运行方式: DevEco Studio → 右键 entry → Run 'OhosTest'
 */
import { describe, it, expect } from '@ohos/hypium';
import {
  DeviceRepository,
  DeviceCacheEntry,
} from 'common';

export default function deviceDeleteSyncTest(): void {
  describe('DeviceViewModel_DeleteSync', () => {

    /**
     * remove 应将设备从缓存中清除，并标记为已删除
     */
    it('should_remove_device_from_cache_and_mark_deleted', 0, async (done: () => void) => {
      const repo: DeviceRepository = DeviceRepository.getInstance();
      await repo.clear();

      const entry: DeviceCacheEntry = {
        deviceId: 'light_01',
        deviceType: 'light',
        displayName: 'light_01',
        room: '默认房间',
        favorite: false,
        lastSeenAt: Date.now(),
      };
      await repo.save(entry);

      expect(repo.has('light_01')).assertTrue();
      expect(repo.isDeleted('light_01')).assertFalse();

      await repo.remove('light_01');

      expect(repo.has('light_01')).assertFalse();
      expect(repo.isDeleted('light_01')).assertTrue();

      done();
    });

    /**
     * 删除不存在的设备也应将其加入黑名单
     */
    it('should_mark_nonexistent_as_deleted', 0, async (done: () => void) => {
      const repo: DeviceRepository = DeviceRepository.getInstance();
      await repo.clear();

      await repo.remove('nonexistent_device');

      expect(repo.isDeleted('nonexistent_device')).assertTrue();

      done();
    });

    /**
     * restoreDeleted 从黑名单中移除设备
     */
    it('should_restore_deleted_device', 0, async (done: () => void) => {
      const repo: DeviceRepository = DeviceRepository.getInstance();
      await repo.clear();

      await repo.remove('ac_01');
      expect(repo.isDeleted('ac_01')).assertTrue();

      await repo.restoreDeleted('ac_01');
      expect(repo.isDeleted('ac_01')).assertFalse();

      done();
    });

    /**
     * isDeleted 对从未保存的设备应返回 false
     */
    it('should_return_false_for_isDeleted_never_saved', 0, async (done: () => void) => {
      const repo: DeviceRepository = DeviceRepository.getInstance();
      await repo.clear();
      expect(repo.isDeleted('never_existed')).assertFalse();
      done();
    });

    /**
     * clear 清空所有缓存和黑名单
     */
    it('should_clear_deleted_ids_on_clear', 0, async (done: () => void) => {
      const repo: DeviceRepository = DeviceRepository.getInstance();
      await repo.clear();

      const entry: DeviceCacheEntry = {
        deviceId: 'door_01',
        deviceType: 'door',
        displayName: 'door_01',
        room: '默认房间',
        favorite: false,
        lastSeenAt: Date.now(),
      };
      await repo.save(entry);
      await repo.remove('door_01');

      expect(repo.isDeleted('door_01')).assertTrue();

      await repo.clear();

      expect(repo.has('door_01')).assertFalse();
      expect(repo.isDeleted('door_01')).assertFalse();

      done();
    });

  });
}
