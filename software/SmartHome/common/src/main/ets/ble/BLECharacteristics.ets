// ============================================================
// common/ble/BLECharacteristics.ets
// BLE 配网服务 UUID 常量
//

//
// 自定义 128-bit UUID 基于标准 BLE Base UUID:
//   0000XXXX-0000-1000-8000-00805F9B34FB
//   XXXX 分别对应 0xFF01 (Service) / 0xFF02 (Write) / 0xFF03 (Notify)
// ============================================================

export class BLECharacteristics {
  /** 配网服务 UUID (0xFF01) */
  static readonly SERVICE_UUID: string =
    '0000FF01-0000-1000-8000-00805F9B34FB';

  /** 下发通道 UUID (0xFF02) — Write, APP → ESP32 */
  static readonly PROVISION_WRITE_UUID: string =
    '0000FF02-0000-1000-8000-00805F9B34FB';

  /** 状态通道 UUID (0xFF03) — Notify, ESP32 → APP */
  static readonly PROVISION_NOTIFY_UUID: string =
    '0000FF03-0000-1000-8000-00805F9B34FB';
}
