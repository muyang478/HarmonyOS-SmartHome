// ============================================================
// common/network/ApiEndpoints.ets
// API 端点常量定义
//

//
// 统一管理所有 API 端点路径，避免硬编码散落各处。
// 新增端点只需在此添加常量，由 NetworkService 通用封装调用。
// ============================================================

export class ApiEndpoints {
  // ---- 设备管理 ----

  /** GET  健康检查 */
  static readonly HEALTH = '/api/v1/health';

  /** GET  拉取全量设备状态 */
  static readonly DEVICES = '/api/v1/devices';

  /** POST 下发控制指令 → /api/v1/devices/{deviceId}/action */
  static readonly DEVICE_ACTION = '/api/v1/devices/{deviceId}/action';

  /** POST 新设备注册 + AES 密钥同步 */
  static readonly DEVICE_REGISTER = '/api/v1/devices/register';

  /** DELETE 删除设备注册信息 */
  static readonly DEVICE_DELETE = '/api/v1/devices/{deviceId}';

  // ---- WebSocket ----

  /** WSS 长连接端点 */
  static readonly WS = '/api/v1/ws';

  // ---- 路径参数替换 ----

  /**
   * 生成设备控制指令路径
   *
   * @param deviceId 设备 ID，如 "light_01"
   * @returns 替换后的路径，如 "/api/v1/devices/light_01/action"
   */
  static deviceAction(deviceId: string): string {
    return ApiEndpoints.DEVICE_ACTION.replace('{deviceId}', deviceId);
  }

  /**
   * 生成设备删除路径
   *
   * @param deviceId 设备 ID，如 "light_01"
   * @returns 替换后的路径，如 "/api/v1/devices/light_01"
   */
  static deviceDelete(deviceId: string): string {
    return ApiEndpoints.DEVICE_DELETE.replace('{deviceId}', deviceId);
  }
}
