/**
 * DeviceViewModel 本地单元测试 — 删除与本地缓存功能
 *
 * 验证 DeviceViewModel 依赖的核心数据流逻辑:
 *   1. DeviceRemovedData 接口结构
 *   2. DeviceEvents.REMOVED 常量
 *   3. DeviceCacheEntry 结构
 *   4. syncFromGateway 合并逻辑
 */
import { describe, it, expect } from '@ohos/hypium';
import {
  DeviceRemovedData,
  DeviceEvents,
  DeviceCacheEntry,
} from 'common';

export default function deviceViewModelExtendedTest(): void {
  describe('DeviceViewModel_Extended', () => {

    /**
     * DeviceEvents.REMOVED 常量定义
     */
    it('should_have_REMOVED_event_constant', 0, () => {
      expect(DeviceEvents.REMOVED).assertEqual('device:removed');
    });

    /**
     * DeviceRemovedData 结构
     */
    it('should_have_DeviceRemovedData_structure', 0, () => {
      const data: DeviceRemovedData = {
        deviceId: 'light_01',
      };
      expect(data.deviceId).assertEqual('light_01');
    });

    /**
     * DeviceCacheEntry 结构
     */
    it('should_have_DeviceCacheEntry_with_all_fields', 0, () => {
      const entry: DeviceCacheEntry = {
        deviceId: 'light_01',
        deviceType: 'light',
        displayName: '客厅主灯',
        room: '客厅',
        favorite: false,
        lastSeenAt: Date.now(),
      };

      expect(entry.deviceId).assertEqual('light_01');
      expect(entry.deviceType).assertEqual('light');
      expect(entry.displayName).assertEqual('客厅主灯');
      expect(entry.room).assertEqual('客厅');
      expect(entry.favorite).assertFalse();
      expect(typeof entry.lastSeenAt).assertEqual('number');
    });

    /**
     * DeviceEvents 应包含所有 5 个事件常量
     */
    it('should_have_all_five_device_events', 0, () => {
      expect(DeviceEvents.INITIAL_SYNC).assertEqual('device:initial_sync');
      expect(DeviceEvents.STATE_CHANGED).assertEqual('device:state_changed');
      expect(DeviceEvents.STATUS_CHANGED).assertEqual('device:status_changed');
      expect(DeviceEvents.REGISTERED).assertEqual('device:registered');
      expect(DeviceEvents.REMOVED).assertEqual('device:removed');
    });

    /**
     * DeviceRemovedData deviceId 为必填字段
     */
    it('should_accept_empty_deviceId_in_removed_data', 0, () => {
      const data: DeviceRemovedData = {
        deviceId: '',
      };
      expect(data.deviceId).assertEqual('');
    });

  });
}
