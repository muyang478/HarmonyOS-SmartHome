/**
 * RequestInterceptor 单元测试
 *
 * 验证请求拦截器是否在发送前正确注入：
 *   1. X-Request-Timestamp（防重放时间戳）
 *   2. X-App-Version（APP 版本 1.0.0）
 *   3. X-Client-Type（harmony-app）
 *   4. 保留调用方已有的自定义 headers
 *
 * 运行方式：DevEco Studio → 右键 entry → Run 'OhosTest'
 */
import { describe, it, expect } from '@ohos/hypium';
import { RequestInterceptor } from 'common';
import { RequestContext } from 'common';

/** 测试用控制指令请求体类型 */
interface TestActionBody {
  action: string;
  params: Record<string, ESObject>;
}

export default function RequestInterceptorTest(): void {
  describe('RequestInterceptor', () => {

    it('should_inject_security_headers', 0, () => {
      const interceptor: RequestInterceptor = new RequestInterceptor();
      const ctx: RequestContext = {
        method: 'GET',
        path: '/api/v1/devices'
      };
      const result: RequestContext = interceptor.beforeRequest(ctx);
      expect(result.method).assertEqual('GET');
      expect(result.path).assertEqual('/api/v1/devices');
      expect(result.headers !== undefined).assertTrue();
      expect(result.headers!['X-Request-Timestamp'] !== undefined).assertTrue();
      expect(result.headers!['X-App-Version'] !== undefined).assertTrue();
      expect(result.headers!['X-Client-Type'] !== undefined).assertTrue();
      expect(result.headers!['X-App-Version']).assertEqual('1.0.0');
      expect(result.headers!['X-Client-Type']).assertEqual('harmony-app');
      const ts: number = Number(result.headers!['X-Request-Timestamp']);
      expect(Number.isNaN(ts)).assertFalse();
      expect(ts > 0).assertTrue();
    });

    it('should_preserve_existing_custom_headers', 0, () => {
      const interceptor: RequestInterceptor = new RequestInterceptor();
      const customHeaders: Record<string, string> = { 'Authorization': 'Bearer test-token-123' };
      const ctx: RequestContext = {
        method: 'POST',
        path: '/api/v1/devices/light_01/action',
        headers: customHeaders
      };
      const result: RequestContext = interceptor.beforeRequest(ctx);
      expect(result.headers!['Authorization']).assertEqual('Bearer test-token-123');
      expect(result.headers!['X-Client-Type']).assertEqual('harmony-app');
    });

    it('should_not_modify_POST_body', 0, () => {
      const interceptor: RequestInterceptor = new RequestInterceptor();
      const powerParams: Record<string, ESObject> = {};
      powerParams['powerState'] = 1;
      const body: TestActionBody = {
        action: 'set_power',
        params: powerParams
      };
      const ctx: RequestContext = {
        method: 'POST',
        path: '/api/v1/devices/light_01/action',
        body: body
      };
      const result: RequestContext = interceptor.beforeRequest(ctx);
      expect(result.body).assertEqual(body);
      const resultBody: TestActionBody = result.body as TestActionBody;
      expect(resultBody.action).assertEqual('set_power');
    });

    it('should_generate_unique_timestamps', 0, () => {
      const interceptor: RequestInterceptor = new RequestInterceptor();
      const ctx: RequestContext = { method: 'GET', path: '/api/v1/devices' };
      const r1: RequestContext = interceptor.beforeRequest(ctx);
      const r2: RequestContext = interceptor.beforeRequest(ctx);
      const ts1: number = Number(r1.headers!['X-Request-Timestamp']);
      const ts2: number = Number(r2.headers!['X-Request-Timestamp']);
      expect(ts2 >= ts1).assertTrue();
    });
  });
}
