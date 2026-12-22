// ============================================================
// common/repository/UserPreferenceStore.ets
// 用户偏好存储 — 网关地址、房间配置等持久化
//

//
// 核心职责:
//   1. 封装 @ohos.data.preferences 轻量级 KV 存储
//   2. 持久化网关地址、用户房间配置等偏好
//   3. 提供类型安全的 get/set/remove 接口
//
// 使用流程:
//   EntryAbility.onCreate():
//     await UserPreferenceStore.getInstance().init(context);
//     → AppStorage 初始化全局可观察状态
// ============================================================

import preferences from '@ohos.data.preferences';
import { BusinessError } from '@ohos.base';
import { Logger } from '../utils/Logger';
import { StorageKeys, UserPreferences, StoreResult } from './RepositoryTypes';

const TAG = 'UserPreferenceStore';

/** Preferences 存储文件名 */
const STORE_NAME = 'smarthome_prefs';

export class UserPreferenceStore {
  private static instance: UserPreferenceStore;

  /** Preferences 实例 */
  private prefs: preferences.Preferences | null = null;

  /** 是否已初始化 */
  private initialized: boolean = false;

  private constructor() {
    // 私有构造函数，确保单例
  }

  static getInstance(): UserPreferenceStore {
    if (!UserPreferenceStore.instance) {
      UserPreferenceStore.instance = new UserPreferenceStore();
    }
    return UserPreferenceStore.instance;
  }

  // ============================================================
  // 生命周期
  // ============================================================

  /**
   * 初始化 Preferences 存储
   *
   * 在 EntryAbility.onCreate() 中最先调用。
   *
   * @param context 应用上下文
   */
  async init(context: Context): Promise<void> {
    if (this.initialized) {
      Logger.warn(TAG, '已初始化，跳过重复 init');
      return;
    }

    try {
      this.prefs = await preferences.getPreferences(context, STORE_NAME);
      this.initialized = true;
      Logger.info(TAG, 'Preferences 存储已初始化');
    } catch (err) {
      const error = err as BusinessError;
      Logger.error(TAG, 'Preferences 初始化失败');
      throw new Error(`Preferences 初始化失败: ${error.message}`);
    }
  }

  // ============================================================
  // 字符串值
  // ============================================================

  /**
   * 设置字符串值
   */
  async setString(key: string, value: string): Promise<StoreResult> {
    return this.setSafe(key, value);
  }

  /**
   * 获取字符串值
   */
  async getString(key: string, defaultValue: string = ''): Promise<string> {
    return this.getSafe<string>(key, defaultValue);
  }

  // ============================================================
  // 布尔值
  // ============================================================

  /**
   * 设置布尔值
   */
  async setBoolean(key: string, value: boolean): Promise<StoreResult> {
    return this.setSafe(key, value);
  }

  /**
   * 获取布尔值
   */
  async getBoolean(key: string, defaultValue: boolean = false): Promise<boolean> {
    return this.getSafe<boolean>(key, defaultValue);
  }

  // ============================================================
  // 数值
  // ============================================================

  /**
   * 设置数值
   */
  async setNumber(key: string, value: number): Promise<StoreResult> {
    return this.setSafe(key, value);
  }

  /**
   * 获取数值
   */
  async getNumber(key: string, defaultValue: number = 0): Promise<number> {
    return this.getSafe<number>(key, defaultValue);
  }

  // ============================================================
  // JSON 对象
  // ============================================================

  /**
   * 存储 JSON 对象（内部序列化为字符串）
   */
  async setObject(key: string, value: Object): Promise<StoreResult> {
    try {
      const jsonStr = JSON.stringify(value);
      return await this.setString(key, jsonStr);
    } catch (err) {
      Logger.error(TAG, 'setObject 序列化失败');
      return { success: false, error: String(err) };
    }
  }

  /**
   * 读取 JSON 对象（内部从字符串反序列化）
   */
  async getObject<T extends Object>(key: string, defaultValue?: T): Promise<T | undefined> {
    try {
      const jsonStr = await this.getSafe<string>(key, '');
      if (!jsonStr) {
        return defaultValue;
      }
      return JSON.parse(jsonStr) as T;
    } catch (err) {
      Logger.warn(TAG, 'getObject 反序列化失败');
      return defaultValue;
    }
  }

  // ============================================================
  // 删除
  // ============================================================

  /**
   * 删除指定键
   */
  async remove(key: string): Promise<StoreResult> {
    if (!this.prefs) {
      return { success: false, error: 'Preferences 未初始化' };
    }

    try {
      await this.prefs.delete(key);
      return { success: true };
    } catch (err) {
      const error = err as BusinessError;
      Logger.error(TAG, '删除失败');
      return { success: false, error: error.message };
    }
  }

  /**
   * 清空所有存储
   */
  async clear(): Promise<StoreResult> {
    if (!this.prefs) {
      return { success: false, error: 'Preferences 未初始化' };
    }

    try {
      await this.prefs.clear();
      return { success: true };
    } catch (err) {
      const error = err as BusinessError;
      Logger.error(TAG, '清空失败');
      return { success: false, error: error.message };
    }
  }

  // ============================================================
  // WiFi SSID 持久化
  // ============================================================

  /**
   * 保存上次使用的 WiFi SSID（配网成功后调用）
   */
  async saveLastWifiSSID(ssid: string): Promise<void> {
    await this.setString(StorageKeys.LAST_WIFI_SSID, ssid);
    Logger.info(TAG, 'WiFi SSID 已保存');
  }

  /**
   * 获取上次使用的 WiFi SSID
   */
  async getLastWifiSSID(): Promise<string> {
    return await this.getString(StorageKeys.LAST_WIFI_SSID, '');
  }

  // ============================================================
  // 批量操作
  // ============================================================

  /**
   * 获取完整的用户偏好对象
   */
  async getAllPreferences(): Promise<UserPreferences> {
    const gatewayBaseUrl = await this.getString(StorageKeys.GATEWAY_BASE_URL, '');
    const gatewayWSSUrl = await this.getString(StorageKeys.GATEWAY_WSS_URL, '');
    const gatewayHost = await this.getString(StorageKeys.GATEWAY_HOST, '');
    const gatewayConfigured = await this.getBoolean(StorageKeys.GATEWAY_CONFIGURED, false);
    const securityLogEnabled = await this.getBoolean(StorageKeys.SECURITY_LOG_ENABLED, false);
    const rooms = await this.getObject<string[]>('rooms', ['默认房间']);

    return {
      gatewayBaseUrl: gatewayBaseUrl,
      gatewayWSSUrl: gatewayWSSUrl,
      gatewayHost: gatewayHost,
      gatewayConfigured: gatewayConfigured,
      rooms: rooms || ['默认房间'],
      securityLogEnabled: securityLogEnabled,
    };
  }

  /**
   * 保存网关配置
   */
  async saveGatewayConfig(
    baseUrl: string,
    wssUrl: string,
    host: string
  ): Promise<StoreResult> {
    try {
      await this.setString(StorageKeys.GATEWAY_BASE_URL, baseUrl);
      await this.setString(StorageKeys.GATEWAY_WSS_URL, wssUrl);
      await this.setString(StorageKeys.GATEWAY_HOST, host);
      await this.setBoolean(StorageKeys.GATEWAY_CONFIGURED, true);
      Logger.info(TAG, '网关配置已保存');
      return { success: true };
    } catch (err) {
      Logger.error(TAG, '保存网关配置失败');
      return { success: false, error: String(err) };
    }
  }

  /**
   * 清空网关配置，回到未配置状态
   *
   * 删除所有网关相关的持久化键值，不触及设备缓存等无关数据。
   */
  async clearGatewayConfig(): Promise<StoreResult> {
    try {
      await this.remove(StorageKeys.GATEWAY_BASE_URL);
      await this.remove(StorageKeys.GATEWAY_WSS_URL);
      await this.remove(StorageKeys.GATEWAY_HOST);
      await this.remove(StorageKeys.GATEWAY_CONFIGURED);
      Logger.info(TAG, '网关配置已清空');
      return { success: true };
    } catch (err) {
      Logger.error(TAG, '清空网关配置失败');
      return { success: false, error: String(err) };
    }
  }

  /**
   * 通用设置方法
   */
  private async setSafe(key: string, value: string | boolean | number): Promise<StoreResult> {
    if (!this.prefs) {
      return { success: false, error: 'Preferences 未初始化' };
    }

    try {
      await this.prefs.put(key, value);
      await this.prefs.flush();
      return { success: true };
    } catch (err) {
      const error = err as BusinessError;
      Logger.error(TAG, '写入失败');
      return { success: false, error: error.message };
    }
  }

  /**
   * 通用读取方法
   */
  private async getSafe<T extends string | boolean | number>(key: string, defaultValue: T): Promise<T> {
    if (!this.prefs) {
      return defaultValue;
    }

    try {
      const value = await this.prefs.get(key, defaultValue) as T;
      return value;
    } catch (err) {
      const error = err as BusinessError;
      Logger.warn(TAG, '读取失败');
      return defaultValue;
    }
  }
}
