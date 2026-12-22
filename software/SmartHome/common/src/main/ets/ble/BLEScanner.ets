// ============================================================
// common/ble/BLEScanner.ets
// BLE 广播扫描器 — 扫描 SmartHome_ 前缀的配网设备
//

// ============================================================

import ble from '@ohos.bluetooth.ble';
import { access } from '@kit.ConnectivityKit';
import { Logger } from '../utils/Logger';
import { ScanResult } from './BLETypes';

const TAG = 'BLEScanner';

/**
 * 检查蓝牙是否已开启
 * @returns true 表示蓝牙已开启，false 表示未开启
 */
export function isBluetoothEnabled(): boolean {
  try {
    const state: access.BluetoothState = access.getState();
    return state === access.BluetoothState.STATE_ON;
  } catch (err) {
    return false;
  }
}

/** BLE 广播名过滤前缀 */
const SCAN_NAME_PREFIX: string = 'SmartHome_';

/** 默认扫描超时 (毫秒) */
const DEFAULT_SCAN_TIMEOUT: number = 30000;

/**
 * BLE 扫描器 (单例)
 */
export class BLEScanner {
  private static instance: BLEScanner;
  private scanTimer: number | null = null;
  private isActive: boolean = false;

  private constructor() {}

  static getInstance(): BLEScanner {
    if (!BLEScanner.instance) {
      BLEScanner.instance = new BLEScanner();
    }
    return BLEScanner.instance;
  }

  /**
   * 停止当前扫描
   *
   * 取消扫描定时器、停止 BLE 扫描、移除事件监听。
   * 在页面销毁或用户主动停止扫描时调用。
   */
  stopScanning(): void {
    if (!this.isActive) {
      return;
    }
    this.isActive = false;
    if (this.scanTimer !== null) {
      clearTimeout(this.scanTimer);
      this.scanTimer = null;
    }
    try {
      ble.stopBLEScan();
    } catch (err) {
      Logger.warn(TAG, '停止 BLE 扫描时出错');
    }
    ble.off('BLEDeviceFind');
    Logger.info(TAG, 'BLE 扫描已停止');
  }

  /**
   * 扫描 SmartHome_ 设备，返回第一个匹配设备
   *
   * @param timeoutMs 扫描超时时间 (毫秒)，默认 15000
   * @throws 超时或扫描失败时抛出 Error
   */
  scanForDevice(timeoutMs: number = 15000): Promise<ScanResult> {
    return new Promise<ScanResult>(
      (resolve: (value: ScanResult) => void, reject: (reason: Error) => void) => {

        // 不传 filter —— HarmonyOS ScanFilter.name 是精确匹配而非前缀匹配
        // 前缀过滤由 BLEDeviceFind 回调中的 startsWith 完成
        const scanOptions: ble.ScanOptions = {
          interval: 500,
          dutyMode: ble.ScanDuty.SCAN_MODE_LOW_POWER,
          matchMode: ble.MatchMode.MATCH_MODE_AGGRESSIVE,
        } as ble.ScanOptions;

        let timer: number | null = null;

        ble.on('BLEDeviceFind', (data: Array<ble.ScanResult>) => {
          for (const result of data) {
            const deviceName: string = result.deviceName || '';

            if (deviceName.startsWith(SCAN_NAME_PREFIX)) {
              ble.stopBLEScan();
              if (timer !== null) {
                clearTimeout(timer);
              }

              const scanResult: ScanResult = {
                deviceId: result.deviceId,
                deviceName: deviceName,
                rssi: result.rssi,
                macAddress: BLEScanner.extractMacFromName(deviceName),
              };

              Logger.info(TAG, '发现设备');
              resolve(scanResult);
              return;
            }
          }
        });

        try {
          if (!isBluetoothEnabled()) {
            reject(new Error('蓝牙未开启，请先打开蓝牙后再搜索设备'));
            return;
          }
          ble.startBLEScan(null, scanOptions);
          Logger.info(TAG, 'BLE 扫描已启动 (过滤 SmartHome_ 前缀)');
        } catch (err) {
          const msg: string = `BLE 扫描启动失败: ${err}`;
          Logger.error(TAG, msg);
          reject(new Error(msg));
          return;
        }

        timer = setTimeout(() => {
          ble.stopBLEScan();
          ble.off('BLEDeviceFind');
          reject(new Error('未发现 SmartHome_ 设备，请确认设备已进入配网模式'));
        }, timeoutMs);
      }
    );
  }

  /**
   * 扫描所有 SmartHome_ 设备，每次发现设备立即通过回调通知
   *
   * 与 scanForDevice 不同，此方法持续扫描直到超时，收集所有匹配设备。
   * 通过 onDeviceFound 回调实现实时增量通知，同时最终 resolve 返回完整列表。
   *
   * @param onDeviceFound 发现新设备时的回调（去重后的设备信息）
   * @param timeoutMs 扫描超时时间 (毫秒)，默认 30000
   * @returns 扫描到的设备列表 (按 RSSI 降序)，可能为空数组
   */
  scanForDevices(onDeviceFound?: (device: ScanResult) => void, timeoutMs: number = DEFAULT_SCAN_TIMEOUT): Promise<ScanResult[]> {
    return new Promise<ScanResult[]>(
      (resolve: (value: ScanResult[]) => void, reject: (reason: Error) => void) => {

        // 不传 filter —— HarmonyOS ScanFilter.name 是精确匹配而非前缀匹配
        // 前缀过滤由 BLEDeviceFind 回调中的 startsWith 完成
        const scanOptions: ble.ScanOptions = {
          interval: 500,
          dutyMode: ble.ScanDuty.SCAN_MODE_LOW_POWER,
          matchMode: ble.MatchMode.MATCH_MODE_AGGRESSIVE,
        } as ble.ScanOptions;

        const foundDevices: Map<string, ScanResult> = new Map<string, ScanResult>();

        ble.on('BLEDeviceFind', (data: Array<ble.ScanResult>) => {
          for (const result of data) {
            const deviceName: string = result.deviceName || '';

            if (deviceName.startsWith(SCAN_NAME_PREFIX)) {
              const existing: ScanResult | undefined = foundDevices.get(result.deviceId);
              if (!existing || result.rssi > existing.rssi) {
                const scanResult: ScanResult = {
                  deviceId: result.deviceId,
                  deviceName: deviceName,
                  rssi: result.rssi,
                  macAddress: BLEScanner.extractMacFromName(deviceName),
                };
                foundDevices.set(result.deviceId, scanResult);
                Logger.info(TAG, '发现设备');

                // 实时回调通知
                if (onDeviceFound) {
                  onDeviceFound(scanResult);
                }
              }
            }
          }
        });

        try {
          if (!isBluetoothEnabled()) {
            reject(new Error('蓝牙未开启，请先打开蓝牙后再搜索设备'));
            return;
          }
          ble.startBLEScan(null, scanOptions);
          this.isActive = true;
          Logger.info(TAG, 'BLE 扫描已启动 (收集全部 SmartHome_ 设备)');
        } catch (err) {
          const msg: string = `BLE 扫描启动失败: ${err}`;
          Logger.error(TAG, msg);
          reject(new Error(msg));
          return;
        }

        const timer: number = setTimeout(() => {
          ble.stopBLEScan();
          ble.off('BLEDeviceFind');
          this.isActive = false;
          this.scanTimer = null;

          const devices: ScanResult[] = [];
          foundDevices.forEach((d: ScanResult) => {
            devices.push(d);
          });
          devices.sort((a: ScanResult, b: ScanResult) => b.rssi - a.rssi);

          Logger.info(TAG, `扫描完成: 共发现 ${devices.length} 台 SmartHome_ 设备`);
          resolve(devices);
        }, timeoutMs);

        this.scanTimer = timer;
      }
    );
  }

  /**
   * 从广播名提取 MAC 地址后缀
   * SmartHome_Light_0A2B → 0A2B
   */
  static extractMacFromName(deviceName: string): string {
    const parts: string[] = deviceName.split('_');
    return parts[parts.length - 1] || '';
  }
}
