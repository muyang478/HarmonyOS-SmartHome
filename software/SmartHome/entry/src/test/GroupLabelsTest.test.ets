/**
 * GroupLabels 单元测试 — 验证分组标签常量
 *
 * 覆盖: 分组标签值正确性
 */
import { describe, it, expect } from '@ohos/hypium';
import { GroupLabels } from 'common';

export default function groupLabelsTest(): void {
  describe('GroupLabels', () => {

    it('should_have_expected_labels', 0, () => {
      expect(GroupLabels.BOOL).assertEqual('控制开关');
      expect(GroupLabels.ENUM).assertEqual('其它设置');
      expect(GroupLabels.RANGE).assertEqual('参数调节');
      expect(GroupLabels.READONLY).assertEqual('实时数据');
    });

    it('should_have_readonly_label_not_other', 0, () => {
      expect(GroupLabels.READONLY === '实时数据').assertTrue();
    });

  });
}
