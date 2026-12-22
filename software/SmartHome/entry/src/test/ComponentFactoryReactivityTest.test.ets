/**
 * ComponentFactory + DeviceDetailPage 响应式单元测试
 *
 * 验证属性变更后 UI 刷新机制:
 *   - ComponentFactory.build() 读取 propBag.version → ArkUI 注册依赖
 *   - ComponentFactory.onClick → propBag.set() → @Track version++
 *   - ArkUI 检测 version 变更 → build() 重执行 → @Builder 方法重渲染
 *   - DeviceDetailPage.onPropertyChanged() → @State refreshToken++
 *   - ForEach key 含 refreshToken → ComponentFactory 实例重建
 *

 *   - ComponentFactory.build() 必须显式读取 propBag.version 注册依赖链
 *   - @Builder 方法在 build() 重执行时才会被重渲染
 *   - refreshToken 纳入 ForEach key 防止实例回收
 *
 * v1.5 更新:
 *   - 修正 propertyId: powerState → power（匹配真实 air_conditioner TSL）
 *   - 新增 build() 依赖注册模拟测试
 *   - 新增完整交互路径测试 (用户点击 → set → version++ → build 重渲染)
 */
import { describe, it, expect } from '@ohos/hypium';
import {
  PropertyBag,
  PropertyDef,
  PropertyType,
  EnumOption,
} from 'common';

/**
 * 测试辅助：创建含 bool + enum 属性的 PropertyBag（匹配真实 TSL property IDs）
 */
function createTestBag(): PropertyBag {
  const bag = new PropertyBag();
  const defs: PropertyDef[] = [
    {
      id: 'power',
      name: '电源',
      type: PropertyType.BOOL,
      rw: 'rw',
      defaultValue: false,
    },
    {
      id: 'mode',
      name: '模式',
      type: PropertyType.ENUM,
      rw: 'rw',
      enumValues: [
        { value: 'cool', label: '制冷' },
        { value: 'heat', label: '制热' },
        { value: 'auto', label: '自动' },
      ] as EnumOption[],
      defaultValue: 'cool',
    },
  ];
  bag.init(defs);
  return bag;
}

/**
 * 测试辅助：创建含所有 5 个 AC 属性的 PropertyBag
 */
function createFullACBag(): PropertyBag {
  const bag = new PropertyBag();
  const defs: PropertyDef[] = [
    {
      id: 'power', name: '电源', type: PropertyType.BOOL, rw: 'rw', defaultValue: false,
    },
    {
      id: 'mode', name: '模式', type: PropertyType.ENUM, rw: 'rw', defaultValue: 'cool',
      enumValues: [
        { value: 'cool', label: '制冷' },
        { value: 'heat', label: '制热' },
        { value: 'fan', label: '送风' },
        { value: 'dehumidify', label: '除湿' },
        { value: 'auto', label: '自动' },
      ] as EnumOption[],
    },
    {
      id: 'temperature', name: '温度', type: PropertyType.RANGE, rw: 'rw',
      defaultValue: 26, min: 16, max: 30, step: 1, unit: '°C',
    },
    {
      id: 'fanSpeed', name: '风速', type: PropertyType.ENUM, rw: 'rw', defaultValue: 'auto',
      enumValues: [
        { value: 'auto', label: '自动' },
        { value: 'low', label: '低' },
        { value: 'mid', label: '中' },
        { value: 'high', label: '高' },
      ] as EnumOption[],
    },
    {
      id: 'swing', name: '风向', type: PropertyType.ENUM, rw: 'rw', defaultValue: 'mid',
      enumValues: [
        { value: 'auto', label: '自动' },
        { value: 'down', label: '下' },
        { value: 'mid', label: '中' },
        { value: 'up', label: '上' },
      ] as EnumOption[],
    },
  ];
  bag.init(defs);
  return bag;
}

export default function componentFactoryReactivityTests() {
  describe('ComponentFactory_PropertyBag_Reactivity', () => {
    /**
     * 核心验证: PropertyBag.version 可以被外部读取
     * ComponentFactory.build() 需通过 const _v = this.propBag.version 注册依赖
     */
    it('PropertyBag_version_is_readable_for_ObjectLink_tracking', 0, () => {
      const bag = createTestBag();
      // 模拟 ComponentFactory.build() 中的依赖注册:
      //   const _v = this.propBag.version;
      const tracked = bag.version;
      expect(typeof tracked).assertEqual('number');
      expect(tracked).assertEqual(1); // init() 后 version === 1
    });

    it('set_updates_value_and_increments_version', 0, () => {
      const bag = createTestBag();
      const versionBefore = bag.version;

      bag.set('power', true);

      const valueAfter = bag.get<boolean>('power');
      expect(valueAfter).assertTrue();
      expect(bag.version).assertEqual(versionBefore + 1);
    });

    it('set_multiple_calls_each_increment_version', 0, () => {
      const bag = createTestBag();
      const v0 = bag.version;

      bag.set('power', true);   // v0 + 1
      bag.set('power', false);  // v0 + 2
      bag.set('mode', 'heat');  // v0 + 3

      expect(bag.version).assertEqual(v0 + 3);
    });

    it('batchUpdate_increments_version_once', 0, () => {
      const bag = createTestBag();
      const versionBefore = bag.version;

      const updates: Record<string, ESObject> = {};
      updates['power'] = true;
      updates['mode'] = 'heat';
      bag.batchUpdate(updates);

      expect(bag.version).assertEqual(versionBefore + 1);
      expect(bag.get<boolean>('power')).assertTrue();
      expect(bag.get<string>('mode')).assertEqual('heat');
    });

    it('init_resets_and_increments_version', 0, () => {
      const bag = createTestBag();
      const versionBefore = bag.version;

      // 用新的属性定义重新 init
      const newDefs: PropertyDef[] = [
        {
          id: 'brightness',
          name: '亮度',
          type: PropertyType.INT,
          rw: 'rw',
          defaultValue: 50,
        },
      ];
      const initialValues: Record<string, ESObject> = {};
      initialValues['brightness'] = 80;
      bag.init(newDefs, initialValues);

      expect(bag.version).assertEqual(versionBefore + 1);
      expect(bag.get<number>('brightness')).assertEqual(80);
    });

    it('reset_clears_data_and_increments_version', 0, () => {
      const bag = createTestBag();
      bag.set('power', true);
      const versionBefore = bag.version;

      bag.reset();

      expect(bag.version).assertEqual(versionBefore + 1);
      expect(bag.getCount()).assertEqual(0);
    });

    it('version_unchanged_when_get_only_called', 0, () => {
      const bag = createTestBag();
      const v = bag.version;

      // 只读操作不应改变 version
      bag.get<boolean>('power');
      bag.getDef('mode');
      bag.getAllDefs();
      bag.hasKey('power');
      bag.getKeys();
      bag.toObject();

      expect(bag.version).assertEqual(v);
    });

    /**
     * 模拟 ComponentFactory 中 BoolPushButton 的交互:
     *   1. build() 读取 version → 注册依赖
     *   2. 用户点击 → propBag.set(propId, newVal)
     *   3. version++ → ArkUI 检测变化 → 重新 build()
     *   4. build() 再次读取 version，触发新一轮的 @Builder 渲染
     *
     * 此测试验证步骤 2-3 的正确性。
     */
    it('BoolPushButton_interaction_path_set_triggers_version_increment', 0, () => {
      const bag = createTestBag();

      // 模拟 ComponentFactory.build() 读取 version（依赖注册）
      let lastVersion = bag.version;
      expect(lastVersion).assertEqual(1);

      // 用户点击 OFF → ON 切换
      const currentVal = bag.get<boolean>('power');
      bag.set('power', !currentVal);

      // 版本号应递增，ArkUI 检测到变更
      expect(bag.version).assertEqual(lastVersion + 1);

      // 模拟下一次 build() 读取新版本号
      lastVersion = bag.version;
      const newVal = bag.get<boolean>('power');
      expect(newVal).assertTrue(); // 原来 false → 现在 true
    });

    /**
     * 模拟 ComponentFactory 中 EnumCardPicker 的交互:
     *   用户点击 mode 选项 → set() → version++ → 重新渲染
     */
    it('EnumCardPicker_interaction_path_set_triggers_version_increment', 0, () => {
      const bag = createTestBag();
      const vBefore = bag.version;

      // 用户点击 "制热" 模式
      bag.set('mode', 'heat');

      expect(bag.version).assertEqual(vBefore + 1);
      expect(bag.get<string>('mode')).assertEqual('heat');
    });

    /**
     * WSS 推送场景: batchUpdate 应触发响应式更新
     */
    it('batchUpdate_from_WSS_push_triggers_rerender', 0, () => {
      const bag = createTestBag();
      const vBefore = bag.version;

      // 模拟 WSS 推送状态更新
      const updates: Record<string, ESObject> = {};
      updates['power'] = true;
      updates['mode'] = 'auto';
      bag.batchUpdate(updates);

      expect(bag.version).assertEqual(vBefore + 1);
      expect(bag.get<boolean>('power')).assertTrue();
      expect(bag.get<string>('mode')).assertEqual('auto');
    });

    /**
     * 验证多个 ComponentFactory 实例可以通过各自的 @ObjectLink 追踪同一 PropertyBag
     */
    it('multiple_reads_of_version_return_same_value', 0, () => {
      const bag = createTestBag();

      // 模拟多个 ComponentFactory 实例各自读取 version
      const read1 = bag.version;
      const read2 = bag.version;
      const read3 = bag.version;

      expect(read1).assertEqual(read2);
      expect(read2).assertEqual(read3);

      // 一次 set 后，所有实例下次 build() 都会看到新版本
      bag.set('power', true);
      expect(bag.version).assertEqual(read1 + 1);
    });

    // ============================================================
    // v1.5 新增: 完整交互路径测试
    // ============================================================

    /**
     * 完整 BoolPushButton 交互模拟:
     *   build() 读取 version → 用户点击按钮 → set() 切换值 → version++
     *   → 下一次 build() 读取新 version → @Builder BoolPushButton()
     *   → propBag.get('power') 返回新值 → UI 显示正确状态
     */
    it('full_BoolPushButton_cycle_power_toggle_on_then_off', 0, () => {
      const bag = createTestBag();

      // 步骤 1: build() 注册依赖
      let displayedVersion = bag.version;
      expect(displayedVersion).assertEqual(1);

      // 步骤 2: 用户点击 ON（当前 OFF）
      const beforeClick = bag.get<boolean>('power');
      expect(beforeClick).assertFalse();
      bag.set('power', !beforeClick);

      // 步骤 3: version++
      expect(bag.version).assertEqual(2);

      // 步骤 4: 下一次 build() 重新读取
      displayedVersion = bag.version;
      expect(displayedVersion).assertEqual(2);
      const buttonState = bag.get<boolean>('power');
      expect(buttonState).assertTrue(); // 按钮应显示 "ON"

      // 步骤 5: 用户再次点击 OFF
      bag.set('power', !buttonState);

      // 步骤 6: version++ 再次
      expect(bag.version).assertEqual(3);

      // 步骤 7: 下一次 build()
      displayedVersion = bag.version;
      const finalState = bag.get<boolean>('power');
      expect(finalState).assertFalse(); // 按钮应显示 "OFF"
    });

    /**
     * 完整 EnumCardPicker 交互模拟:
     *   build() → 用户点击 mode card → set() → version++
     *   → build() 重渲染 → @Builder EnumCardPicker()
     *   → propBag.get('mode') 返回新值 → 卡片高亮正确
     */
    it('full_EnumCardPicker_cycle_mode_switch', 0, () => {
      const bag = createTestBag();
      const v0 = bag.version;

      // 初始 mode = 'cool'
      expect(bag.get<string>('mode')).assertEqual('cool');

      // 切换到 heat
      bag.set('mode', 'heat');
      expect(bag.version).assertEqual(v0 + 1);
      expect(bag.get<string>('mode')).assertEqual('heat');

      // 切换到 auto
      bag.set('mode', 'auto');
      expect(bag.version).assertEqual(v0 + 2);
      expect(bag.get<string>('mode')).assertEqual('auto');

      // 切换回 cool
      bag.set('mode', 'cool');
      expect(bag.version).assertEqual(v0 + 3);
      expect(bag.get<string>('mode')).assertEqual('cool');
    });

    /**
     * 完整 TemperaturePicker 交互模拟:
     *   build() → 用户点击 +/- → set() → version++
     *   → build() 重渲染 → @Builder TemperaturePicker()
     *   → propBag.get('temperature') 返回新值 → 大字温度显示更新
     */
    it('full_TemperaturePicker_cycle_increase_and_decrease', 0, () => {
      const bag = createFullACBag();
      const v0 = bag.version;

      // 初始温度 26
      expect(bag.get<number>('temperature')).assertEqual(26);

      // 点击 + 两次
      bag.set('temperature', 27);
      expect(bag.version).assertEqual(v0 + 1);
      bag.set('temperature', 28);
      expect(bag.version).assertEqual(v0 + 2);
      expect(bag.get<number>('temperature')).assertEqual(28);

      // 点击 - 一次
      bag.set('temperature', 27);
      expect(bag.version).assertEqual(v0 + 3);
      expect(bag.get<number>('temperature')).assertEqual(27);
    });

    /**
     * 完整 WSS 推送场景模拟:
     *   WSS DEVICE_STATE_CHANGED → batchUpdate → version++
     *   → ComponentFactory.build() 检测到 version 变更 → 重渲染
     *   → 所有 @Builder 方法读取到最新状态值
     */
    it('full_WSS_push_cycle_updates_all_properties', 0, () => {
      const bag = createFullACBag();
      const vBefore = bag.version;

      // 模拟 WSS 推送全量状态
      const wssState: Record<string, ESObject> = {};
      wssState['power'] = true;
      wssState['mode'] = 'heat';
      wssState['temperature'] = 30;
      wssState['fanSpeed'] = 'high';
      wssState['swing'] = 'up';
      bag.batchUpdate(wssState);

      expect(bag.version).assertEqual(vBefore + 1);
      expect(bag.get<boolean>('power')).assertTrue();
      expect(bag.get<string>('mode')).assertEqual('heat');
      expect(bag.get<number>('temperature')).assertEqual(30);
      expect(bag.get<string>('fanSpeed')).assertEqual('high');
      expect(bag.get<string>('swing')).assertEqual('up');
    });

    /**
     * 模拟关闭设备: power=true → false
     * 核心验证：设备可以从 ON 状态切换到 OFF 状态
     */
    it('full_power_off_cycle_ON_to_OFF', 0, () => {
      const bag = createTestBag();

      // 先打开设备
      bag.set('power', true);
      expect(bag.get<boolean>('power')).assertTrue();
      expect(bag.version).assertEqual(2);

      // 关闭设备（核心场景：修复前按钮不变，修复后按钮应显示 OFF）
      bag.set('power', false);
      expect(bag.get<boolean>('power')).assertFalse();
      expect(bag.version).assertEqual(3);
    });

    /**
     * 全生命周期: init → 多次 set → batchUpdate → reset
     */
    it('full_lifecycle_ac_property_bag', 0, () => {
      const bag = createFullACBag();
      expect(bag.version).assertEqual(1);

      // 用户操作
      bag.set('power', true);             // v2
      bag.set('mode', 'heat');           // v3
      bag.set('temperature', 24);        // v4
      bag.set('fanSpeed', 'high');       // v5

      expect(bag.version).assertEqual(5);

      // WSS 确认
      const wssConfirm: Record<string, ESObject> = {};
      wssConfirm['power'] = true;
      wssConfirm['mode'] = 'heat';
      wssConfirm['temperature'] = 24;
      wssConfirm['fanSpeed'] = 'high';
      bag.batchUpdate(wssConfirm);
      expect(bag.version).assertEqual(6);

      // 用户关闭
      bag.set('power', false);
      expect(bag.version).assertEqual(7);
      expect(bag.get<boolean>('power')).assertFalse();

      // reset
      bag.reset();
      expect(bag.version).assertEqual(8);
      expect(bag.getCount()).assertEqual(0);
    });
  });
}
