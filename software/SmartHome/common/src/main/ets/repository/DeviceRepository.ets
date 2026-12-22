// ============================================================
// common/repository/DeviceRepository.ets
// 设备数据仓库 — 本地缓存 + 远程同步
//

//
// 核心职责:
//   1. 维护本地设备缓存（用户自定义名称、房间分配、收藏）
//   2. 持久化设备元数据至 Preferences
//   3. 与 NetworkService 配合实现远程数据同步
//   4. 为 DeviceViewModel 提供数据源
//
// 与 DeviceViewModel 的区别:
//   - DeviceViewModel 管理运行时设备状态（PropertyBag、在线状态）
//   - DeviceRepository 管理持久化设备元数据（自定义名称、房间、收藏）
// ============================================================

import { Logger } from '../utils/Logger';
import { UserPreferenceStore } from './UserPreferenceStore';
import { DeviceCacheEntry, DeviceCacheMap, StoreResult } from './RepositoryTypes';
import { DeviceInfo } from '../network/NetworkTypes';

const TAG = 'DeviceRepository';

/** 缓存存储键 */
const DEVICE_CACHE_KEY = 'deviceCache';
/** 已删除设备集合键 */
const DELETED_IDS_KEY = 'deletedDeviceIds';

export class DeviceRepository {
  private static instance: DeviceRepository;

  /** 内存缓存（与持久化存储保持同步） */
  private cache: Map<string, DeviceCacheEntry> = new Map();

  /** 已删除设备 ID 集合（持久化到 Preferences，防止 WSS/MQTT 静默重建） */
  private deletedIds: Set<string> = new Set();

  /** 是否已加载持久化数据 */
  private loaded: boolean = false;

  private constructor() {
    // 私有构造函数，确保单例
  }

  static getInstance(): DeviceRepository {
    if (!DeviceRepository.instance) {
      DeviceRepository.instance = new DeviceRepository();
    }
    return DeviceRepository.instance;
  }

  // ============================================================
  // 生命周期
  // ============================================================

  /**
   * 从持久化存储加载设备缓存到内存
   *
   * 在 EntryAbility.onCreate() 中，UserPreferenceStore 初始化后调用。
   */
  async load(): Promise<void> {
    if (this.loaded) {
      return;
    }

    const store = UserPreferenceStore.getInstance();
    const cached = await store.getObject<DeviceCacheMap>(DEVICE_CACHE_KEY);
    if (cached) {
      const keys = Object.keys(cached);
      for (let i = 0; i < keys.length; i++) {
        const entry = (cached as Record<string, DeviceCacheEntry>)[keys[i]];
        this.cache.set(keys[i], entry);
      }
    }

    // 加载已删除设备列表（持久化黑名单）
    const deleted = await store.getObject<string[]>(DELETED_IDS_KEY);
    if (deleted && typeof deleted.length === 'number') {
      for (let i = 0; i < deleted.length; i++) {
        this.deletedIds.add(deleted[i]);
      }
    }

    this.loaded = true;
    Logger.info(TAG, `设备缓存已加载: ${this.cache.size} 条记录, ${this.deletedIds.size} 条黑名单`);
  }

  /**
   * 将内存缓存持久化到存储
   */
  private async persist(): Promise<void> {
    const store = UserPreferenceStore.getInstance();
    const map: Record<string, DeviceCacheEntry> = {};
    this.cache.forEach((entry, deviceId) => {
      map[deviceId] = entry;
    });
    await store.setObject(DEVICE_CACHE_KEY, map);
  }

  // ============================================================
  // CRUD 操作
  // ============================================================

  /**
   * 获取指定设备的缓存条目
   */
  get(deviceId: string): DeviceCacheEntry | undefined {
    return this.cache.get(deviceId);
  }

  /**
   * 获取所有缓存的设备
   */
  getAll(): DeviceCacheEntry[] {
    const result: DeviceCacheEntry[] = [];
    this.cache.forEach((entry: DeviceCacheEntry) => {
      result.push(entry);
    });
    return result;
  }

  /**
   * 获取所有设备 ID 列表
   */
  getDeviceIds(): string[] {
    const result: string[] = [];
    this.cache.forEach((_: DeviceCacheEntry, key: string) => {
      result.push(key);
    });
    return result;
  }

  /**
   * 获取缓存设备数量
   */
  getCount(): number {
    return this.cache.size;
  }

  /**
   * 保存或更新设备缓存条目
   */
  async save(entry: DeviceCacheEntry): Promise<StoreResult> {
    try {
      this.cache.set(entry.deviceId, entry);
      await this.persist();
      Logger.debug(TAG, '设备缓存已保存');
      return { success: true, data: entry };
    } catch (err) {
      Logger.error(TAG, '保存设备缓存失败');
      return { success: false, error: String(err) };
    }
  }

  /**
   * 更新设备显示名称
   */
  async updateDisplayName(deviceId: string, displayName: string): Promise<StoreResult> {
    const entry = this.cache.get(deviceId);
    if (!entry) {
      return { success: false, error: `设备 "${deviceId}" 不在缓存中` };
    }

    entry.displayName = displayName;
    this.cache.set(deviceId, entry);
    await this.persist();

    return { success: true, data: entry };
  }

  /**
   * 更新设备房间
   */
  async updateRoom(deviceId: string, room: string): Promise<StoreResult> {
    const entry = this.cache.get(deviceId);
    if (!entry) {
      return { success: false, error: `设备 "${deviceId}" 不在缓存中` };
    }

    entry.room = room;
    this.cache.set(deviceId, entry);
    await this.persist();

    return { success: true, data: entry };
  }

  /**
   * 切换收藏状态
   */
  async toggleFavorite(deviceId: string): Promise<StoreResult> {
    const entry = this.cache.get(deviceId);
    if (!entry) {
      return { success: false, error: `设备 "${deviceId}" 不在缓存中` };
    }

    entry.favorite = !entry.favorite;
    this.cache.set(deviceId, entry);
    await this.persist();

    return { success: true, data: entry };
  }

  /**
   * 更新最后在线时间
   */
  async updateLastSeen(deviceId: string, timestamp: number): Promise<void> {
    const entry = this.cache.get(deviceId);
    if (!entry) {
      return;
    }

    entry.lastSeenAt = timestamp;
    this.cache.set(deviceId, entry);
    await this.persist();
  }

  /**
   * 删除设备缓存
   */
  async remove(deviceId: string): Promise<StoreResult> {
    try {
      this.cache.delete(deviceId);
      this.deletedIds.add(deviceId);
      await this.persist();
      await this.persistDeletedIds();
      Logger.info(TAG, '设备缓存已删除');
      return { success: true };
    } catch (err) {
      Logger.error(TAG, '删除设备缓存失败');
      return { success: false, error: String(err) };
    }
  }

  /**
   * 清空所有设备缓存
   */
  async clear(): Promise<StoreResult> {
    try {
      this.cache.clear();
      this.deletedIds.clear();
      const store = UserPreferenceStore.getInstance();
      await store.remove(DEVICE_CACHE_KEY);
      await store.remove(DELETED_IDS_KEY);
      Logger.info(TAG, '所有设备缓存已清空');
      return { success: true };
    } catch (err) {
      Logger.error(TAG, '清空设备缓存失败');
      return { success: false, error: String(err) };
    }
  }

  /**
   * 将已删除设备 ID 集合持久化
   */
  private async persistDeletedIds(): Promise<void> {
    const store = UserPreferenceStore.getInstance();
    const arr: string[] = [];
    this.deletedIds.forEach((id: string) => {
      arr.push(id);
    });
    await store.setObject(DELETED_IDS_KEY, arr);
  }

  /**
   * 检查设备是否在缓存中
   */
  has(deviceId: string): boolean {
    return this.cache.has(deviceId);
  }

  /**
   * 检查设备是否已被显式删除（在删除黑名单中）
   */
  isDeleted(deviceId: string): boolean {
    return this.deletedIds.has(deviceId);
  }

  /**
   * 恢复已删除设备（从黑名单移除，允许重新配网）
   */
  async restoreDeleted(deviceId: string): Promise<void> {
    this.deletedIds.delete(deviceId);
    await this.persistDeletedIds();
    Logger.info(TAG, '设备已从黑名单恢复');
  }

  /**
   * 确保设备在缓存中（不存在则创建默认条目）
   */
  async ensureEntry(deviceId: string, deviceType: string): Promise<DeviceCacheEntry> {
    let entry = this.cache.get(deviceId);
    if (!entry) {
      entry = {
        deviceId: deviceId,
        deviceType: deviceType,
        displayName: deviceId,
        room: '默认房间',
        favorite: false,
        lastSeenAt: Date.now(),
      };
      await this.save(entry);
    }
    // 配网成功时从黑名单恢复（支持删除后重新配网）
    if (this.deletedIds.has(deviceId)) {
      await this.restoreDeleted(deviceId);
    }
    return entry;
  }

  /**
   * 从网关设备列表同步本地缓存
   *
   * 合并网关切当前设备列表，保留用户自定义的 displayName/room。
   * 网关侧不存在的设备不会被自动清除（由显式删除操作处理）。
   */
  syncFromGateway(devices: DeviceInfo[]): void {
    for (let i = 0; i < devices.length; i++) {
      const device = devices[i];
      const existing = this.cache.get(device.deviceId);
      if (existing) {
        existing.lastSeenAt = device.lastUpdateTime || Date.now();
        if (device.state) {
          existing.state = device.state;
        }
        this.cache.set(device.deviceId, existing);
      } else {
        this.cache.set(device.deviceId, {
          deviceId: device.deviceId,
          deviceType: device.deviceType,
          displayName: device.deviceId,
          room: '默认房间',
          favorite: false,
          lastSeenAt: device.lastUpdateTime || Date.now(),
          state: device.state,
        });
      }
    }
    this.persist();
  }

  /**
   * 更新设备状态快照到本地缓存
   */
  async updateDeviceState(deviceId: string, state: Record<string, ESObject>): Promise<void> {
    const entry = this.cache.get(deviceId);
    if (entry) {
      entry.state = state;
      this.cache.set(deviceId, entry);
      await this.persist();
    }
  }
}
