/**
 * EntryFormAbility — 服务卡片 FormExtensionAbility
 *
 * 提供桌面小组件，展示设备数量与在线状态概览。

 *
 * 生命周期:
 *   onAddForm → 创建卡片 → 返回初始 formBindingData
 *   onUpdateForm → 定时更新 → 拉取最新数据
 *   onRemoveForm → 删除卡片
 */

import { FormExtensionAbility, formBindingData, formInfo } from '@kit.FormKit';
import { Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN = 0x0000;

export default class EntryFormAbility extends FormExtensionAbility {

  /**
   * 卡片首次创建时调用，返回初始绑定数据。
   */
  onAddForm(want: Want): formBindingData.FormBindingData {
    hilog.info(DOMAIN, 'testTag', '%{private}s', 'EntryFormAbility onAddForm');

    const formData: Record<string, string | number> = {
      'title': 'SmartHome',
      'deviceCount': 0,
      'onlineCount': 0,
      'timestamp': new Date().getTime(),
    };

    return formBindingData.createFormBindingData(formData);
  }

  /**
   * 卡片需要更新数据时调用（由 updateDuration 或 formProvider.updateForm 触发）。
   */
  onUpdateForm(formId: string): void {
    hilog.info(DOMAIN, 'testTag', 'EntryFormAbility onUpdateForm, formId: %{private}s', formId);

    const updatedData: Record<string, string | number> = {
      'title': 'SmartHome',
      'deviceCount': 0,
      'onlineCount': 0,
      'timestamp': new Date().getTime(),
    };

    const formData = formBindingData.createFormBindingData(updatedData);
    formBindingData.createFormBindingData(updatedData);
  }

  /**
   * 卡片可见性变化时调用（切换到后台/前台）。
   */
  onChangeFormVisibility(newStatus: Record<string, number>): void {
    hilog.info(DOMAIN, 'testTag',
      'EntryFormAbility onChangeFormVisibility: %{private}s', JSON.stringify(newStatus));
  }

  /**
   * 系统事件通知（如时间变更）。
   */
  onFormEvent(formId: string, message: string): void {
    hilog.info(DOMAIN, 'testTag',
      'EntryFormAbility onFormEvent, formId: %{private}s, message: %{private}s', formId, message);
  }

  /**
   * 卡片被移除时调用。
   */
  onRemoveForm(formId: string): void {
    hilog.info(DOMAIN, 'testTag',
      'EntryFormAbility onRemoveForm, formId: %{private}s', formId);
  }

  /**
   * Ability 销毁前调用。
   */
  onDestroy(): void {
    hilog.info(DOMAIN, 'testTag', '%{private}s', 'EntryFormAbility onDestroy');
  }
}
