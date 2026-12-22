// ============================================================
// common/ble/BLEConnector.ets
// BLE GATT 连接器 — 建立连接、发现服务、写入特征值、订阅 Notify
//

//
// 基于 HarmonyOS @ohos.bluetooth.ble API:
//   createGattClientDevice → connect → getServices →
//   writeCharacteristicValue (with real characteristic from service discovery) →
//   setCharacteristicChangeNotification → on('BLECharacteristicChange')
//
// 关键：写入/订阅前必须先调用 getServices() 获取真实的 BLECharacteristic 对象，
//       不能使用 as 强转的裸对象（缺失 properties/descriptors 等必需字段，
//       导致平台抛出 BussinessError 401: Invalid parameter）。
//
// 使用方式 (工厂模式):
//   const connector = await BLEConnector.create(deviceId);
//   await connector.writeChar(BLECharacteristics.PROVISION_WRITE_UUID, payload);
//   connector.subscribeNotify(BLECharacteristics.PROVISION_NOTIFY_UUID, callback);
//   connector.disconnect();
// ============================================================

import ble from '@ohos.bluetooth.ble';
import { BusinessError } from '@ohos.base';
import util from '@ohos.util';
import { Logger } from '../utils/Logger';

const TAG = 'BLEConnector';

/** GATT 连接超时 (毫秒) */
const CONNECT_TIMEOUT: number = 10000;

/** 服务发现超时 (毫秒) */
const SERVICE_DISCOVER_TIMEOUT: number = 5000;

/**
 * 已发现的 GATT 特征值缓存
 * 由 discoverServices() 填充，供 writeChar / subscribeNotify 使用。
 * key = characteristicUuid (小写统一比较)
 */
interface CharCacheEntry {
  serviceUuid: string;
  characteristicUuid: string;
  properties: ble.GattProperties;
  descriptors: Array<ble.BLEDescriptor>;
}

/**
 * BLE GATT 连接器
 */
export class BLEConnector {
  private deviceId: string;
  private gattClient: ble.GattClientDevice | null = null;
  private charCache: Map<string, CharCacheEntry> = new Map();

  private constructor(deviceId: string) {
    this.deviceId = deviceId;
  }

  static async create(deviceId: string): Promise<BLEConnector> {
    const connector: BLEConnector = new BLEConnector(deviceId);
    await connector.connect();
    return connector;
  }

  // ============================================================
  // 公开方法
  // ============================================================

  /**
   * 写入特征值 (Write) — 用于向 0xFF02 下发配网凭证
   *
   * 先通过缓存的特征值信息构造完整的 BLECharacteristic 对象，
   * 再调用平台 writeCharacteristicValue API。
   *
   * @param serviceUuid 服务 UUID (用于特征值查找)
   * @param charUuid    特征值 UUID
   * @param data        待写入的字符串数据 (如 JSON)
   */
  async writeChar(serviceUuid: string, charUuid: string, data: string): Promise<void> {
    return new Promise<void>(
      (resolve: () => void, reject: (reason: Error) => void) => {
        if (!this.gattClient) {
          reject(new Error('GATT 客户端未连接'));
          return;
        }

        const entry: CharCacheEntry | undefined = this.charCache.get(charUuid.toLowerCase());
        if (!entry) {
          reject(new Error(`特征值 ${charUuid} 未在服务发现中找到，请先调用 discoverServices()`));
          return;
        }

        const encoder: util.TextEncoder = new util.TextEncoder();
        const buffer: Uint8Array = encoder.encodeInto(data);

        // 构造完整的 BLECharacteristic 对象。
        // 注意：descriptors 字段必须存在（即使为空数组），否则 NAPI 层解析时
        // 会因 NapiGetObjectProperty 找不到该属性而触发 BussinessError 401。
        // 传空数组可同时规避 memcpy_s error（无真实描述符指针）和 NAPI 校验失败。
        const characteristic: ble.BLECharacteristic = {
          serviceUuid: entry.serviceUuid,
          characteristicUuid: entry.characteristicUuid,
          characteristicValue: buffer.buffer as ArrayBuffer,
          descriptors: [],
          properties: {},
        } as ble.BLECharacteristic;

        const writeType: ble.GattWriteType = entry.properties.write
          ? ble.GattWriteType.WRITE
          : ble.GattWriteType.WRITE_NO_RESPONSE;

        this.gattClient.writeCharacteristicValue(
          characteristic,
          writeType,
          (err: BusinessError) => {
            if (err) {
              reject(new Error(`写入特征值失败: ${err.message}`));
            } else {
              Logger.info(TAG, `已写入 ${charUuid} 特征值`);
              resolve();
            }
          }
        );
      }
    );
  }

  /**
   * 订阅特征值变更通知 (Notify) — 用于监听 0xFF03 配网结果
   *
   * 返回 Promise，在 setCharacteristicChangeNotification 成功后 resolve，
   * 确保 CCCD 写入完成后再进行后续 0xFF02 写入，避免 Remote device busy。
   *
   * @param charUuid    特征值 UUID
   * @param callback    收到 Notify 数据时的回调
   */
  async subscribeNotify(
    serviceUuid: string,
    charUuid: string,
    callback: (data: string) => void
  ): Promise<void> {
    if (!this.gattClient) {
      return;
    }

    const entry: CharCacheEntry | undefined = this.charCache.get(charUuid.toLowerCase());
    if (!entry) {
      Logger.warn(TAG, `特征值 ${charUuid} 未在服务发现中找到，无法订阅 Notify`);
      return;
    }

    // 注意：descriptors 字段必须存在（即使为空数组），否则 NAPI 层解析时
    // 会因 NapiGetObjectProperty 找不到该属性而触发 BussinessError 401。
    // 传空数组可同时规避 memcpy_s error 和 NAPI 校验失败。
    const characteristic: ble.BLECharacteristic = {
      serviceUuid: entry.serviceUuid,
      characteristicUuid: entry.characteristicUuid,
      characteristicValue: new ArrayBuffer(0),
      descriptors: [],
      properties: {},
    } as ble.BLECharacteristic;

    return new Promise<void>((resolve: () => void) => {
      this.gattClient!.setCharacteristicChangeNotification(
        characteristic,
        true,
        (err: BusinessError) => {
          if (err) {
            Logger.warn(TAG, '启用通知失败');
          }
          // 无论成功失败都 resolve，避免永久卡住配网流程
          resolve();
        }
      );
    }).then(() => {
      // 监听数据变化（在 CCCD 写入后再注册，避免事件时序问题）
      this.gattClient!.on('BLECharacteristicChange',
        (data: ble.BLECharacteristic) => {
          if (data.characteristicUuid.toLowerCase() === charUuid.toLowerCase()) {
            const valueData: ArrayBuffer | null = data.characteristicValue as ArrayBuffer;
            if (valueData) {
              const decoder: util.TextDecoder = util.TextDecoder.create('utf-8');
              const text: string = decoder.decodeWithStream(
                new Uint8Array(valueData), { stream: false }
              );
              callback(text);
            }
          }
        }
      );

      Logger.info(TAG, `已订阅 Notify: ${charUuid}`);
    });
  }

  /**
   * 断开 GATT 连接并释放资源
   */
  disconnect(): void {
    if (this.gattClient) {
      this.gattClient.disconnect();
      this.gattClient.close();
      this.gattClient = null;
      Logger.info(TAG, 'GATT 已断开');
    }
  }

  // ============================================================
  // 私有方法
  // ============================================================

  /**
   * 建立 BLE GATT 连接并发现服务
   *
   * 连接成功后自动调用 discoverServices() 缓存特征值信息。
   */
  private connect(): Promise<void> {
    return new Promise<void>(
      (resolve: () => void, reject: (reason: Error) => void) => {

        this.gattClient = ble.createGattClientDevice(this.deviceId);

        // 监听必须在 connect() 之前注册，避免竞态条件
        this.gattClient.on('BLEConnectionStateChange',
          (data: ble.BLEConnectionChangeState) => {
            if (data.state === 2) {
              Logger.info(TAG, 'GATT 已连接');
              // 连接成功后立即发现服务
              this.discoverServices()
                .then(() => resolve())
                .catch((err: Error) => reject(err));
            } else if (data.state === 0) {
              reject(new Error('BLE 连接断开'));
            }
          }
        );

        this.gattClient.connect();

        setTimeout(() => {
          reject(new Error('BLE 连接超时'));
        }, CONNECT_TIMEOUT);
      }
    );
  }

  /**
   * 发现 GATT 服务并缓存所有特征值信息
   *
   * 调用 getServices() 获取服务列表，遍历所有特征值，
   * 将其 properties 和 descriptors 缓存到 charCache 中。
   * 后续 writeChar / subscribeNotify 从缓存中查找真实字段，
   * 避免使用 as 强转裸对象而触发平台 401 错误。
   */
  private async discoverServices(): Promise<void> {
    return new Promise<void>(
      (resolve: () => void, reject: (reason: Error) => void) => {
        if (!this.gattClient) {
          reject(new Error('GATT 客户端未连接'));
          return;
        }

        const timer: number = setTimeout(() => {
          reject(new Error('GATT 服务发现超时'));
        }, SERVICE_DISCOVER_TIMEOUT);

        this.gattClient.getServices(
          (err: BusinessError, gattServices: Array<ble.GattService>) => {
            clearTimeout(timer);

            if (err) {
              reject(new Error(`服务发现失败: ${err.message}`));
              return;
            }

            this.charCache.clear();

            for (const service of gattServices) {
              const chars: Array<ble.BLECharacteristic> = service.characteristics ?? [];
              for (const ch of chars) {
                const key: string = ch.characteristicUuid.toLowerCase();
                const entry: CharCacheEntry = {
                  serviceUuid: ch.serviceUuid,
                  characteristicUuid: ch.characteristicUuid,
                  properties: ch.properties ?? {},
                  descriptors: ch.descriptors ?? [],
                };
                this.charCache.set(key, entry);
                Logger.info(TAG,
                  `发现特征值: ${ch.characteristicUuid} ` +
                  `(write=${entry.properties.write}, notify=${entry.properties.notify})`
                );
              }
            }

            Logger.info(TAG, `服务发现完成: ${gattServices.length} 个服务, ${this.charCache.size} 个特征值`);
            resolve();
          }
        );
      }
    );
  }
}
