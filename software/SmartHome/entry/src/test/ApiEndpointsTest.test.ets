/**
 * ApiEndpoints 单元测试
 *
 * 验证 API 端点常量定义的核心功能:
 *   1. 所有端点常量符合协议约定值
 *   2. deviceAction() 正确替换路径参数 {deviceId}
 */
import { describe, it, expect } from '@ohos/hypium';
import { ApiEndpoints } from 'common';

export default function ApiEndpointsTest(): void {
  describe('ApiEndpoints', () => {

    it('should_expose_DEVICES_endpoint', 0, () => {
      expect(ApiEndpoints.DEVICES).assertEqual('/api/v1/devices');
    });

    it('should_expose_DEVICE_ACTION_template_with_placeholder', 0, () => {
      expect(ApiEndpoints.DEVICE_ACTION).assertEqual('/api/v1/devices/{deviceId}/action');
    });

    it('should_expose_DEVICE_REGISTER_endpoint', 0, () => {
      expect(ApiEndpoints.DEVICE_REGISTER).assertEqual('/api/v1/devices/register');
    });

    it('should_expose_WS_endpoint', 0, () => {
      expect(ApiEndpoints.WS).assertEqual('/api/v1/ws');
    });

    it('should_replace_deviceId_in_deviceAction', 0, () => {
      expect(ApiEndpoints.deviceAction('light_01')).assertEqual('/api/v1/devices/light_01/action');
    });

    it('should_handle_deviceId_with_special_chars', 0, () => {
      expect(ApiEndpoints.deviceAction('light_a2b')).assertEqual('/api/v1/devices/light_a2b/action');
    });

    it('should_handle_numeric_deviceId', 0, () => {
      expect(ApiEndpoints.deviceAction('device_007')).assertEqual('/api/v1/devices/device_007/action');
    });
  });
}
