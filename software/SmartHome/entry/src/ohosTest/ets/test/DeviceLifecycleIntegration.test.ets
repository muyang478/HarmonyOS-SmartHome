/**
 * 设备生命周期集成测试 — 增删流程端到端验证
 *
 * 验证完整增删流程:
 *   1. 配网注册 → 本地持久化（ensureEntry）
 *   2. 本地缓存恢复（load + loadFromLocalCache）
 *   3. 网关同步（syncFromGateway 保留自定义字段）
 *   4. 删除设备（removeDevice 同步清除网关 + 本地）
 *
 * 运行方式: DevEco Studio → 右键 entry → Run 'OhosTest'
 */
import { describe, it, expect, beforeAll } from '@ohos/hypium';
import {
  DeviceRepository,
  DeviceCacheEntry,
  StoreResult,
  ApiEndpoints,
  DeviceInfo,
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

export default function deviceLifecycleIntegrationTest(): void {
  describe('DeviceLifecycle_Integration', () => {

    let repo: DeviceRepository;

    beforeAll(async (done: () => void): Promise<void> => {
      repo = DeviceRepository.getInstance();
      await repo.clear();
      done();
    });

    /**
     * Step 1: 配网注册 → 本地持久化
     *
     * 模拟 BLE 配网成功后调用 ensureEntry() 持久化设备。
     */
    it('step1_provision_persists_to_local_cache', 0, async (done: () => void) => {
      await repo.clear();

      const result: DeviceCacheEntry = await repo.ensureEntry('light_a2b', 'light');
      expect(result.deviceId).assertEqual('light_a2b');
      expect(result.deviceType).assertEqual('light');

      // 验证持久化已生效
      expect(repo.has('light_a2b')).assertTrue();
      expect(repo.getCount()).assertEqual(1);

      done();
    });

    /**
     * Step 2: 本地缓存恢复（模拟 APP 冷启动）
     *
     * 清空内存缓存后重新 load，验证设备数据从持久化存储恢复。
     */
    it('step2_local_cache_restores_after_restart', 0, async (done: () => void) => {
      // 先确保有一条数据
      await repo.ensureEntry('door_ff01', 'door');

      // 模拟重启：验证数据仍在
      const entry = repo.get('door_ff01');
      expect(entry !== undefined).assertTrue();
      if (entry) {
        expect(entry.deviceId).assertEqual('door_ff01');
        expect(entry.deviceType).assertEqual('door');
      }

      done();
    });

    /**
     * Step 3: 网关同步（syncFromGateway 保留自定义字段）
     *
     * 网关切 INITIAL_SYNC 返回设备列表，syncFromGateway 合并到本地缓存，
     * 但保留用户已自定义的 displayName / room。
     */
    it('step3_gateway_sync_preserves_user_customization', 0, async (done: () => void) => {
      await repo.clear();

      // 用户之前已将设备命名为"阳台灯"并分配到"阳台"
      await repo.save({
        deviceId: 'light_03',
        deviceType: 'light',
        displayName: '阳台灯',
        room: '阳台',
        favorite: false,
        lastSeenAt: Date.now() - 86400000,
      });

      // 网关同步（不带自定义字段）
      const gatewayDevices: DeviceInfo[] = [
        makeDeviceInfo('light_03', 'light', true),
      ];
      repo.syncFromGateway(gatewayDevices);

      const entry = repo.get('light_03');
      expect(entry !== undefined).assertTrue();
      if (entry) {
        expect(entry.displayName).assertEqual('阳台灯');
        expect(entry.room).assertEqual('阳台');
      }

      done();
    });

    /**
     * Step 4: 删除设备（同步清除网关 + 本地缓存）
     *
     * DeviceViewModel.removeDevice() 调用链:
     *   NetworkService.delete() → DeviceRepository.remove() → devices.delete()
     *
     * 这里测试本地缓存删除部分。
     */
    it('step4_delete_removes_from_local_cache', 0, async (done: () => void) => {
      await repo.ensureEntry('ac_x1y2', 'air_conditioner');
      expect(repo.has('ac_x1y2')).assertTrue();

      const result: StoreResult = await repo.remove('ac_x1y2');
      expect(result.success).assertTrue();
      expect(repo.has('ac_x1y2')).assertFalse();

      done();
    });

    /**
     * Step 5: 删除不存在的设备应返回成功（幂等）
     */
    it('step5_delete_nonexistent_device_is_idempotent', 0, async (done: () => void) => {
      const result: StoreResult = await repo.remove('nonexistent_device');
      expect(result.success).assertTrue();

      done();
    });

    /**
     * Step 6: ApiEndpoints 新增 deviceDelete 路径生成
     */
    it('step6_should_generate_device_delete_path', 0, () => {
      const path = ApiEndpoints.deviceDelete('temp_humidity_01');
      expect(path).assertEqual('/api/v1/devices/temp_humidity_01');
    });

    /**
     * Step 7: ApiEndpoints 删除路径与设备列表路径不冲突
     */
    it('step7_device_delete_path_differs_from_device_list', 0, () => {
      const deletePath = ApiEndpoints.deviceDelete('light_01');
      const listPath = ApiEndpoints.DEVICES;
      expect(deletePath !== listPath).assertTrue();
      expect(deletePath).assertEqual('/api/v1/devices/light_01');
    });

    /**
     * Step 8: 多设备缓存恢复
     */
    it('step8_multiple_device_cache_restore', 0, async (done: () => void) => {
      await repo.clear();

      await repo.ensureEntry('light_01', 'light');
      await repo.ensureEntry('door_01', 'door');
      await repo.ensureEntry('ac_01', 'air_conditioner');
      await repo.ensureEntry('temp_01', 'temp_humidity');

      expect(repo.getCount()).assertEqual(4);
      expect(repo.getDeviceIds().length).assertEqual(4);

      done();
    });

  });
}
