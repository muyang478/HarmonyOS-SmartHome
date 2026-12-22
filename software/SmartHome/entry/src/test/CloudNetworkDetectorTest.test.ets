/**
 * CloudNetworkDetector 本地单元测试
 *
 * 测试纯逻辑（不依赖平台定时器/网络 API）:
 *   1. 单例模式
 *   2. NetworkMode 枚举值正确性
 *   3. 初始状态为 LAN_PREFERRED
 *   4. isCloudActive / isLANPreferred 辅助方法
 *   5. CloudNetworkModeChangedData 接口结构
 */
import { describe, it, expect } from '@ohos/hypium';
import {
  CloudNetworkDetector,
  NetworkMode,
} from 'common';

export default function cloudNetworkDetectorTest(): void {
  describe('CloudNetworkDetector', () => {

    it('应是单例模式', 0, () => {
      const instance1 = CloudNetworkDetector.getInstance();
      const instance2 = CloudNetworkDetector.getInstance();

      expect(instance1 === instance2).assertTrue();
    });

    it('初始模式应为LAN_PREFERRED', 0, () => {
      const detector = CloudNetworkDetector.getInstance();

      expect(detector.getCurrentMode()).assertEqual(NetworkMode.LAN_PREFERRED);
    });

    it('isLANPreferred_初始状态应返回true', 0, () => {
      const detector = CloudNetworkDetector.getInstance();

      expect(detector.isLANPreferred()).assertTrue();
    });

    it('isCloudActive_初始状态应返回false', 0, () => {
      const detector = CloudNetworkDetector.getInstance();

      expect(detector.isCloudActive()).assertFalse();
    });

    it('NetworkMode枚举应包含四个值', 0, () => {
      // 验证枚举完整性
      expect(NetworkMode.LAN_PREFERRED).assertEqual('LAN_PREFERRED');
      expect(NetworkMode.PROBING_CLOUD).assertEqual('PROBING_CLOUD');
      expect(NetworkMode.CLOUD_ACTIVE).assertEqual('CLOUD_ACTIVE');
      expect(NetworkMode.OFFLINE).assertEqual('OFFLINE');
    });

    it('LAN_PREFERRED_不等于_CLOUD_ACTIVE', 0, () => {
      const a: string = NetworkMode.LAN_PREFERRED as string;
      const b: string = NetworkMode.CLOUD_ACTIVE as string;
      expect(a !== b).assertTrue();
    });

    it('PROBING_CLOUD_不等于_OFFLINE', 0, () => {
      const a: string = NetworkMode.PROBING_CLOUD as string;
      const b: string = NetworkMode.OFFLINE as string;
      expect(a !== b).assertTrue();
    });

    it('stopMonitoring_未启动时调用应安全无异常', 0, () => {
      const detector = CloudNetworkDetector.getInstance();

      // stopMonitoring 在未 start 时调用不应抛出异常
      try {
        detector.stopMonitoring();
        expect(true).assertTrue(); // 到达此处则通过
      } catch (_err) {
        expect(false).assertTrue(); // 不应抛出异常
      }
    });
  });
}
