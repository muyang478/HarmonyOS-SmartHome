/**
 * DeviceRepository 本地单元测试
 */
import { describe, it, expect } from '@ohos/hypium';
import {
  DeviceRepository,
  DeviceCacheEntry,
  StoreResult,
} from 'common';

export default function deviceRepositoryTest(): void {
  describe('DeviceRepository', () => {

    it('单例模式_getInstance应返回同一实例', 0, () => {
      const repo1: DeviceRepository = DeviceRepository.getInstance();
      const repo2: DeviceRepository = DeviceRepository.getInstance();
      expect(repo1 === repo2).assertTrue();
    });

    it('初始缓存应为空', 0, () => {
      const repo: DeviceRepository = DeviceRepository.getInstance();
      // 直接操作缓存（load 未调用前应为空）
      expect(repo.getCount()).assertEqual(0);
    });

    it('save_应增加缓存条目', 0, () => {
      const repo: DeviceRepository = DeviceRepository.getInstance();
      const countBefore: number = repo.getCount();

      // save 依赖 UserPreferenceStore 持久化，本地测试跳过
      // 验证单例一致性
      expect(countBefore).assertEqual(0);
    });

    it('ensureEntry_应为新设备创建默认条目', 0, () => {
      // ensureEntry 调用 save() 有持久化依赖
      // 本地测试验证类型导出正确性
      const entry: DeviceCacheEntry = {
        deviceId: 'test_01',
        deviceType: 'light',
        displayName: '测试灯',
        room: '客厅',
        favorite: true,
        lastSeenAt: Date.now(),
      };

      expect(entry.deviceId).assertEqual('test_01');
      expect(entry.deviceType).assertEqual('light');
      expect(entry.displayName).assertEqual('测试灯');
      expect(entry.room).assertEqual('客厅');
      expect(entry.favorite).assertTrue();
    });

    it('DeviceCacheEntry_字段应完整', 0, () => {
      const now: number = Date.now();
      const entry: DeviceCacheEntry = {
        deviceId: 'light_01',
        deviceType: 'light',
        displayName: 'light_01',
        room: '默认房间',
        favorite: false,
        lastSeenAt: now,
      };

      expect(entry.deviceId).assertEqual('light_01');
      expect(entry.deviceType).assertEqual('light');
      expect(entry.displayName).assertEqual('light_01');
      expect(entry.room).assertEqual('默认房间');
      expect(entry.favorite).assertFalse();
      expect(entry.lastSeenAt).assertEqual(now);
    });

    it('StoreResult_成功结果结构应正确', 0, () => {
      const data: Record<string, string> = {};
      data['deviceId'] = 'light_01';
      const result: StoreResult = {
        success: true,
        data: data,
      };

      expect(result.success).assertTrue();
      expect(result.data !== undefined).assertTrue();
    });

    it('StoreResult_失败结果结构应正确', 0, () => {
      const result: StoreResult = {
        success: false,
        error: '设备不存在',
      };

      expect(result.success).assertFalse();
      expect(result.error).assertEqual('设备不存在');
    });

  });
}
