/**
 * CloudApiService 本地单元测试
 *
 * 测试纯逻辑函数（不依赖平台 HTTP API）:
 *   1. getServiceId deviceType→product_id 映射
 *   2. isTokenValid 过期判断
 *   3. 单例模式
 *   4. CloudDeviceState / IoTDA 类型结构验证
 */
import { describe, it, expect } from '@ohos/hypium';
import {
  CloudApiService,
  NetworkMode,
} from 'common';

export default function cloudApiServiceTest(): void {
  describe('CloudApiService', () => {

    it('getServiceId_应根据deviceType返回正确的IoTDAproductId', 0, () => {
      const api = CloudApiService.getInstance();

      expect(api.getServiceId('light')).assertEqual('Light');
      expect(api.getServiceId('light_0a2b')).assertEqual('Light');
      expect(api.getServiceId('door')).assertEqual('Door');
      expect(api.getServiceId('door_ff01')).assertEqual('Door');
      expect(api.getServiceId('air_conditioner')).assertEqual('AC');
      expect(api.getServiceId('air_conditioner_1a2b')).assertEqual('AC');
      expect(api.getServiceId('temp_humidity')).assertEqual('TH');
      expect(api.getServiceId('temp_humidity_3c4d')).assertEqual('TH');
    });

    it('getServiceId_未知deviceType应回退为Light', 0, () => {
      const api = CloudApiService.getInstance();

      expect(api.getServiceId('unknown_device')).assertEqual('Light');
      expect(api.getServiceId('sensor_01')).assertEqual('Light');
    });

    it('getServiceId_temp前缀应识别为TH', 0, () => {
      const api = CloudApiService.getInstance();

      // temp_humidity 前缀 "temp" 匹配
      expect(api.getServiceId('temp_humidity_01')).assertEqual('TH');
      // "temp" 本身也应匹配（回退到 startsWith 逻辑）
      expect(api.getServiceId('temp_sensor')).assertEqual('TH');
    });

    it('初始状态_isTokenValid应返回false', 0, () => {
      const api = CloudApiService.getInstance();

      // 新实例或未调用 fetchToken 时 token 无效
      expect(api.isTokenValid()).assertFalse();
    });

    it('getEndpoint_初始状态应返回空字符串', 0, () => {
      const api = CloudApiService.getInstance();

      expect(api.getEndpoint()).assertEqual('');
    });

    it('应是单例模式', 0, () => {
      const instance1 = CloudApiService.getInstance();
      const instance2 = CloudApiService.getInstance();

      // 严格相等验证单例
      expect(instance1 === instance2).assertTrue();
    });
  });
}
