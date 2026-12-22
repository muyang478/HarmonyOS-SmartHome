/**
 * ResponseInterceptor 单元测试
 *
 * 验证响应拦截器是否在收到响应后正确处理：
 *   1. code=200/201 → 透传成功
 *   2. code=404/500/504 → 抛出 NetworkError + 友好提示
 *   3. 未知错误码 → 降级使用网关原始 message
 *   4. 空 message + 有映射 → 使用映射值
 *
 * 运行方式：DevEco Studio → 右键 entry → Run 'OhosTest'
 */
import { describe, it, expect } from '@ohos/hypium';
import { ResponseInterceptor, NetworkError } from 'common';
import { ApiResponse } from 'common';

interface DeviceListData {
  total: number;
  list: ESObject[];
}

interface RegisterData {
  deviceId: string;
  registeredAt: string;
}

function makeResponse<T>(code: number, message: string, data: T): ApiResponse<T> {
  const response: ApiResponse<T> = {
    code: code,
    message: message,
    timestamp: Date.now(),
    data: data
  };
  return response;
}

const DUMMY_URL: string = 'https://192.168.1.100:3443/api/v1/devices';
const DUMMY_DURATION: number = 42;

export default function ResponseInterceptorTest(): void {
  describe('ResponseInterceptor', () => {

    it('should_pass_through_200_success', 0, () => {
      const interceptor: ResponseInterceptor = new ResponseInterceptor();
      const deviceData: DeviceListData = { total: 3, list: [] };
      const response: ApiResponse<DeviceListData> = makeResponse(200, 'Success', deviceData);
      const result: ApiResponse<DeviceListData> = interceptor.afterResponse(response, DUMMY_URL, DUMMY_DURATION);
      expect(result.code).assertEqual(200);
      expect(result.message).assertEqual('Success');
    });

    it('should_pass_through_201_created', 0, () => {
      const interceptor: ResponseInterceptor = new ResponseInterceptor();
      const regData: RegisterData = {
        deviceId: 'light_a2b',
        registeredAt: '2026-07-11T10:30:00Z'
      };
      const response: ApiResponse<RegisterData> = makeResponse(201, 'Device registered successfully', regData);
      const result: ApiResponse<RegisterData> = interceptor.afterResponse(response, DUMMY_URL, DUMMY_DURATION);
      expect(result.code).assertEqual(201);
    });

    it('should_throw_NetworkError_for_404_with_friendly_message', 0, () => {
      const interceptor: ResponseInterceptor = new ResponseInterceptor();
      const response: ApiResponse<null> = makeResponse(404, 'Device not found', null);
      let thrownErr: NetworkError | null = null;
      try {
        interceptor.afterResponse(response, DUMMY_URL, DUMMY_DURATION);
      } catch (err) {
        thrownErr = err as NetworkError;
      }
      expect(thrownErr !== null).assertTrue();
      expect(thrownErr!.code).assertEqual(404);
      expect(thrownErr!.message).assertEqual('设备不存在或已离线');
    });

    it('should_throw_NetworkError_for_500_with_mapped_message', 0, () => {
      const interceptor: ResponseInterceptor = new ResponseInterceptor();
      const response: ApiResponse<null> = makeResponse(500, 'Internal Server Error', null);
      let thrownErr: NetworkError | null = null;
      try {
        interceptor.afterResponse(response, DUMMY_URL, DUMMY_DURATION);
      } catch (err) {
        thrownErr = err as NetworkError;
      }
      expect(thrownErr !== null).assertTrue();
      expect(thrownErr!.code).assertEqual(500);
      expect(thrownErr!.message).assertEqual('网关内部错误');
    });

    it('should_throw_NetworkError_for_504_timeout', 0, () => {
      const interceptor: ResponseInterceptor = new ResponseInterceptor();
      const response: ApiResponse<null> = makeResponse(504, '设备响应超时', null);
      let thrownErr: NetworkError | null = null;
      try {
        interceptor.afterResponse(response, DUMMY_URL, 5100);
      } catch (err) {
        thrownErr = err as NetworkError;
      }
      expect(thrownErr !== null).assertTrue();
      expect(thrownErr!.code).assertEqual(504);
      expect(thrownErr!.message).assertEqual('设备响应超时，请稍后重试');
    });

    it('should_fallback_to_original_message_for_unknown_error_code', 0, () => {
      const interceptor: ResponseInterceptor = new ResponseInterceptor();
      const response: ApiResponse<null> = makeResponse(418, "I'm a teapot", null);
      let thrownErr: NetworkError | null = null;
      try {
        interceptor.afterResponse(response, DUMMY_URL, DUMMY_DURATION);
      } catch (err) {
        thrownErr = err as NetworkError;
      }
      expect(thrownErr !== null).assertTrue();
      expect(thrownErr!.code).assertEqual(418);
      expect(thrownErr!.message).assertEqual("I'm a teapot");
    });

    it('should_use_mapped_message_when_original_message_is_empty', 0, () => {
      const interceptor: ResponseInterceptor = new ResponseInterceptor();
      const response: ApiResponse<null> = {
        code: 400,
        message: '',
        timestamp: Date.now(),
        data: null
      };
      let thrownErr: NetworkError | null = null;
      try {
        interceptor.afterResponse(response, DUMMY_URL, DUMMY_DURATION);
      } catch (err) {
        thrownErr = err as NetworkError;
      }
      expect(thrownErr !== null).assertTrue();
      expect(thrownErr!.code).assertEqual(400);
      expect(thrownErr!.message).assertEqual('请求参数错误');
    });
  });
}
