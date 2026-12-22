/**
 * Cloud Mode 集成测试 (ohosTest)
 *
 * 在真实设备/模拟器上运行，验证 HTTP 调用和网络层行为:
 *   1. CloudApiService.getServiceId() deviceType→product_id 映射
 *   2. CloudApiService.isTokenValid() Token 有效期判断
 *   3. CloudApiService 单例模式
 *   4. CloudNetworkDetector 初始状态 + 单例模式
 *   5. CloudNetworkDetector NetworkMode 枚举完整性
 *   6. CloudNetworkDetector.stopMonitoring() 安全调用
 *   7. CloudDeviceState state 对象与 PropertyBag 兼容性
 *
 * 注意: 实际的 HTTP 调用（fetchToken、getDeviceShadow、sendCommand）
 * 需要 natapp 隧道 + cloud-backend + IoTDA 全链路在线。
 * 这些场景在集成环境中手动验证，此处覆盖不依赖外部服务的逻辑。
 */
import { describe, it, expect } from '@ohos/hypium';
import {
  CloudApiService,
  CloudNetworkDetector,
  NetworkMode,
  PropertyBag,
  ThingModelRegistry,
  ThingModelDef,
  PropertyDef,
  PropertyType,
} from 'common';

/**
 * 测试辅助：向注册中心注册 light 物模型
 */
function ensureLightModel(): void {
  const registry: ThingModelRegistry = ThingModelRegistry.getInstance();
  if (registry.hasType('light')) {
    return;
  }

  const powerState: PropertyDef = {
    id: 'powerState',
    name: '开关',
    type: PropertyType.BOOL,
    rw: 'rw',
    defaultValue: false,
  };
  const model: ThingModelDef = {
    deviceType: 'light',
    name: '智能灯',
    icon: '💡',
    version: '1.0.0',
    properties: [powerState],
    services: [],
    events: [],
  };
  registry.register(model);
}

export default function cloudModeIntegrationTest(): void {
  describe('CloudMode_Integration', () => {

    /**
     * CloudApiService 集成测试
     */
    describe('CloudApiService', () => {

      it('getServiceId_light设备映射为Light', 0, () => {
        const svc = CloudApiService.getInstance();
        expect(svc.getServiceId('light')).assertEqual('Light');
        expect(svc.getServiceId('light_01')).assertEqual('Light');
      });

      it('getServiceId_door设备映射为Door', 0, () => {
        const svc = CloudApiService.getInstance();
        expect(svc.getServiceId('door')).assertEqual('Door');
        expect(svc.getServiceId('door_02')).assertEqual('Door');
      });

      it('getServiceId_airConditioner映射为AC', 0, () => {
        const svc = CloudApiService.getInstance();
        expect(svc.getServiceId('air_conditioner')).assertEqual('AC');
        expect(svc.getServiceId('air_conditioner_5020')).assertEqual('AC');
      });

      it('getServiceId_tempHumidity映射为TH', 0, () => {
        const svc = CloudApiService.getInstance();
        expect(svc.getServiceId('temp_humidity')).assertEqual('TH');
        expect(svc.getServiceId('temp_humidity_01')).assertEqual('TH');
      });

      it('getServiceId_未知类型回退为Light', 0, () => {
        const svc = CloudApiService.getInstance();
        expect(svc.getServiceId('unknown')).assertEqual('Light');
      });

      it('isTokenValid_未获取Token时返回false', 0, () => {
        const svc = CloudApiService.getInstance();
        expect(svc.isTokenValid()).assertFalse();
      });

      it('getEndpoint_初始为空字符串', 0, () => {
        const svc = CloudApiService.getInstance();
        expect(svc.getEndpoint()).assertEqual('');
      });

      it('getInstance_多次调用返回同一实例', 0, () => {
        const a = CloudApiService.getInstance();
        const b = CloudApiService.getInstance();
        expect(a === b).assertTrue();
      });
    });

    /**
     * CloudNetworkDetector 集成测试
     */
    describe('CloudNetworkDetector', () => {

      it('getInstance_多次调用返回同一实例', 0, () => {
        const a = CloudNetworkDetector.getInstance();
        const b = CloudNetworkDetector.getInstance();
        expect(a === b).assertTrue();
      });

      it('getCurrentMode_初始为LAN_PREFERRED', 0, () => {
        const det = CloudNetworkDetector.getInstance();
        expect(det.getCurrentMode()).assertEqual(NetworkMode.LAN_PREFERRED);
      });

      it('isLANPreferred_初始为true', 0, () => {
        const det = CloudNetworkDetector.getInstance();
        expect(det.isLANPreferred()).assertTrue();
      });

      it('isCloudActive_初始为false', 0, () => {
        const det = CloudNetworkDetector.getInstance();
        expect(det.isCloudActive()).assertFalse();
      });

      it('NetworkMode枚举值完整性', 0, () => {
        expect(NetworkMode.LAN_PREFERRED).assertEqual('LAN_PREFERRED');
        expect(NetworkMode.PROBING_CLOUD).assertEqual('PROBING_CLOUD');
        expect(NetworkMode.CLOUD_ACTIVE).assertEqual('CLOUD_ACTIVE');
        expect(NetworkMode.OFFLINE).assertEqual('OFFLINE');
      });

      it('stopMonitoring_重复调用安全', 0, () => {
        const det = CloudNetworkDetector.getInstance();
        try {
          det.stopMonitoring();
          det.stopMonitoring();
          expect(true).assertTrue();
        } catch (_err) {
          expect(false).assertTrue();
        }
      });
    });

    /**
     * CloudDeviceState ↔ PropertyBag 兼容性集成测试
     */
    describe('PropertyBag_CloudCompatibility', () => {

      it('batchUpdate_从CloudDeviceState更新TSL属性', 0, () => {
        ensureLightModel();
        const registry = ThingModelRegistry.getInstance();
        const defs = registry.getProperties('light');

        const bag = new PropertyBag();
        bag.init(defs);

        // 模拟 CloudApiService.getDeviceShadow() 返回的 camelCase state
        const cloudState: Record<string, ESObject> = {};
        cloudState['powerState'] = true;

        bag.batchUpdate(cloudState);
        expect(bag.get<boolean>('powerState')).assertTrue();
      });

      it('batchUpdate_忽略TSL未定义的云短字段', 0, () => {
        ensureLightModel();
        const registry = ThingModelRegistry.getInstance();
        const defs = registry.getProperties('light');

        const bag = new PropertyBag();
        bag.init(defs);

        const cloudState: Record<string, ESObject> = {};
        cloudState['powerState'] = true;
        cloudState['_cloudMeta'] = 'ignored';

        try {
          bag.batchUpdate(cloudState);
          expect(true).assertTrue();
        } catch (_err) {
          expect(false).assertTrue();
        }
        expect(bag.get<boolean>('powerState')).assertTrue();
      });
    });
  });
}
