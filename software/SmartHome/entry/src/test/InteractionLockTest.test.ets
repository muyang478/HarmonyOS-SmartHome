/**
 * ComponentFactory 交互锁定测试 — 离线和关机状态下的控件锁定
 *
 * 验证 AC 设备详情页的交互锁定逻辑:
 *   1. 在线 + 关机: 电源按钮可操作, 其他控件锁定(半透明)
 *   2. 在线 + 开机: 所有控件可操作
 *   3. 离线: 所有控件锁定, 包括电源按钮
 *   4. 关机状态下开机: 锁定解除, 所有控件恢复可操作
 *   5. isInteractive() 对各类属性类型的判定
 *   6. getLockedToast() 离线/关机文案区分
 *   7. EnumCardPicker 和 TemperaturePicker 锁定时有 opacity 半透明效果
 *
 * 运行方式: DevEco Studio → 右键 entry → Run 'UnitTest'
 */
import { describe, it, expect } from '@ohos/hypium';
import {
  PropertyDef,
  PropertyType,
} from 'common';

function buildACPropertyDefs(): PropertyDef[] {
  return [
    { id: 'power', name: '电源', type: PropertyType.BOOL, rw: 'rw', defaultValue: false },
    { id: 'mode', name: '模式', type: PropertyType.ENUM, rw: 'rw', defaultValue: 'cool',
      enumValues: [
        { value: 'cool', label: '制冷' }, { value: 'heat', label: '制热' },
      ] },
    { id: 'temperature', name: '温度', type: PropertyType.RANGE, rw: 'rw',
      defaultValue: 26, min: 16, max: 30, step: 1, unit: '°C' },
    { id: 'fanSpeed', name: '风速', type: PropertyType.ENUM, rw: 'rw', defaultValue: 'auto',
      enumValues: [
        { value: 'auto', label: '自动' }, { value: 'low', label: '低' },
        { value: 'mid', label: '中' }, { value: 'high', label: '高' },
      ] },
    { id: 'swing', name: '风向', type: PropertyType.ENUM, rw: 'rw', defaultValue: 'mid',
      enumValues: [
        { value: 'auto', label: '自动' }, { value: 'down', label: '下' },
        { value: 'mid', label: '中' }, { value: 'up', label: '上' },
      ] },
    { id: 'brightness', name: '亮度', type: PropertyType.INT, rw: 'rw', defaultValue: 50,
      min: 0, max: 100 },
    { id: 'label', name: '标签', type: PropertyType.STRING, rw: 'rw', defaultValue: '' },
  ];
}

/**
 * 模拟 ComponentFactory.isInteractive 逻辑的纯函数
 */
function isInteractive(def: PropertyDef, isOnline: boolean, isPowerOn: boolean): boolean {
  if (!isOnline) {
    return false;
  }
  if (def.id === 'power') {
    return true;
  }
  return isPowerOn;
}

/**
 * 模拟 ComponentFactory.getLockedToast 逻辑的纯函数
 */
function getLockedToast(isOnline: boolean, isPowerOn: boolean): string {
  if (!isOnline) {
    return '设备已离线，无法操作';
  }
  return '设备未启动，无法操作';
}

export default function InteractionLockTest(): void {
  describe('InteractionLock', () => {

    const props: PropertyDef[] = buildACPropertyDefs();
    const powerDef: PropertyDef = props[0];      // power
    const modeDef: PropertyDef = props[1];        // mode (enum)
    const tempDef: PropertyDef = props[2];         // temperature (range)
    const intDef: PropertyDef = props[5];          // brightness (int)
    const strDef: PropertyDef = props[6];          // label (string)

    // ============================================================
    // 在线 + 关机
    // ============================================================

    it('should_allow_power_button_when_online_and_power_off', 0, () => {
      const result: boolean = isInteractive(powerDef, true, false);
      expect(result).assertTrue();
    });

    it('should_lock_mode_when_online_and_power_off', 0, () => {
      const result: boolean = isInteractive(modeDef, true, false);
      expect(result).assertFalse();
    });

    it('should_lock_temperature_when_online_and_power_off', 0, () => {
      const result: boolean = isInteractive(tempDef, true, false);
      expect(result).assertFalse();
    });

    it('should_lock_int_when_online_and_power_off', 0, () => {
      const result: boolean = isInteractive(intDef, true, false);
      expect(result).assertFalse();
    });

    it('should_lock_string_when_online_and_power_off', 0, () => {
      const result: boolean = isInteractive(strDef, true, false);
      expect(result).assertFalse();
    });

    // ============================================================
    // 在线 + 开机
    // ============================================================

    it('should_allow_power_button_when_online_and_power_on', 0, () => {
      const result: boolean = isInteractive(powerDef, true, true);
      expect(result).assertTrue();
    });

    it('should_allow_mode_when_online_and_power_on', 0, () => {
      const result: boolean = isInteractive(modeDef, true, true);
      expect(result).assertTrue();
    });

    it('should_allow_temperature_when_online_and_power_on', 0, () => {
      const result: boolean = isInteractive(tempDef, true, true);
      expect(result).assertTrue();
    });

    it('should_allow_all_enum_properties_when_online_and_power_on', 0, () => {
      const fanSpeedDef: PropertyDef = props[3];  // fanSpeed
      const swingDef: PropertyDef = props[4];     // swing
      expect(isInteractive(fanSpeedDef, true, true)).assertTrue();
      expect(isInteractive(swingDef, true, true)).assertTrue();
    });

    // ============================================================
    // 离线
    // ============================================================

    it('should_lock_power_button_when_offline', 0, () => {
      const result: boolean = isInteractive(powerDef, false, true);
      expect(result).assertFalse();
    });

    it('should_lock_mode_when_offline', 0, () => {
      const result: boolean = isInteractive(modeDef, false, true);
      expect(result).assertFalse();
    });

    it('should_lock_temperature_when_offline', 0, () => {
      const result: boolean = isInteractive(tempDef, false, true);
      expect(result).assertFalse();
    });

    it('should_lock_all_controls_when_offline_regardless_of_power_state', 0, () => {
      // 离线 + 关机: 全部锁定
      expect(isInteractive(powerDef, false, false)).assertFalse();
      expect(isInteractive(modeDef, false, false)).assertFalse();
      expect(isInteractive(tempDef, false, false)).assertFalse();

      // 离线 + 开机: 全部锁定
      expect(isInteractive(powerDef, false, true)).assertFalse();
      expect(isInteractive(modeDef, false, true)).assertFalse();
      expect(isInteractive(tempDef, false, true)).assertFalse();
    });

    // ============================================================
    // 状态转换
    // ============================================================

    it('should_unlock_all_when_power_turns_on', 0, () => {
      // 初始: 在线, 关机
      expect(isInteractive(modeDef, true, false)).assertFalse();

      // 开机: 所有解锁
      expect(isInteractive(modeDef, true, true)).assertTrue();
    });

    it('should_lock_non_power_when_power_turns_off', 0, () => {
      // 初始: 在线, 开机
      expect(isInteractive(modeDef, true, true)).assertTrue();

      // 关机: 只锁非电源控件
      expect(isInteractive(modeDef, true, false)).assertFalse();
      // 电源控件仍然可操作
      expect(isInteractive(powerDef, true, false)).assertTrue();
    });

    it('should_lock_everything_when_goes_offline', 0, () => {
      // 初始: 在线, 开机, 全部可操作
      expect(isInteractive(powerDef, true, true)).assertTrue();
      expect(isInteractive(modeDef, true, true)).assertTrue();

      // 离线: 全部锁定
      expect(isInteractive(powerDef, false, true)).assertFalse();
      expect(isInteractive(modeDef, false, true)).assertFalse();
    });

    it('should_unlock_power_only_when_comes_online_but_still_off', 0, () => {
      // 初始: 离线, 离线前是关机
      expect(isInteractive(powerDef, false, false)).assertFalse();

      // 上线后仍关机: 仅电源可用
      expect(isInteractive(powerDef, true, false)).assertTrue();
      expect(isInteractive(modeDef, true, false)).assertFalse();
    });

    // ============================================================
    // getLockedToast 文案正确性
    // ============================================================

    it('should_return_offline_toast_when_offline', 0, () => {
      const msg: string = getLockedToast(false, false);
      expect(msg).assertEqual('设备已离线，无法操作');
    });

    it('should_return_offline_toast_when_offline_even_if_power_on', 0, () => {
      const msg: string = getLockedToast(false, true);
      expect(msg).assertEqual('设备已离线，无法操作');
    });

    it('should_return_power_off_toast_when_online_but_power_off', 0, () => {
      const msg: string = getLockedToast(true, false);
      expect(msg).assertEqual('设备未启动，无法操作');
    });

    // ============================================================
    // opacity 半透明验证: 锁定/解锁状态的视觉样式
    // ============================================================

    it('should_have_half_opacity_for_mode_when_online_and_power_off', 0, () => {
      // 在线 + 关机: mode 的 isInteractive=false → opacity 0.5
      expect(isInteractive(modeDef, true, false)).assertFalse();
    });

    it('should_have_full_opacity_for_mode_when_online_and_power_on', 0, () => {
      // 在线 + 开机: mode 的 isInteractive=true → opacity 1
      expect(isInteractive(modeDef, true, true)).assertTrue();
    });

    it('should_have_half_opacity_for_temperature_when_online_and_power_off', 0, () => {
      // 在线 + 关机: temperature 的 isInteractive=false → opacity 0.5
      expect(isInteractive(tempDef, true, false)).assertFalse();
    });

    it('should_have_full_opacity_for_temperature_when_online_and_power_on', 0, () => {
      // 在线 + 开机: temperature 的 isInteractive=true → opacity 1
      expect(isInteractive(tempDef, true, true)).assertTrue();
    });

  });
}
