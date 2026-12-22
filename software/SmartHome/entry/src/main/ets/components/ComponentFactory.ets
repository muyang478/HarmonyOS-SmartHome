// ============================================================
// entry/components/ComponentFactory.ets
// 动态组件工厂 — 根据 PropertyType 将数据映射为 ArkUI 组件
//

//
// 渲染规则:
//   rw='r'       → 只读展示 (Text + 图标 + 颜色)
//   type=bool    → Toggle 开关
//   type=enum    → 分段按钮 (≤3 选项) 或 Select 下拉 (>3 选项)
//   type=range   → Slider + 数值标签
//   type=int     → Stepper 步进器
//   type=float   → TextInput (number 键盘)
//   type=string  → TextInput
//
// 使用方式:
//   ComponentFactory({
//     propDef: def,
//     propBag: this.propBag,
//     onChange: (id, val) => { this.onPropertyChanged(id, val); }
//   })
// ============================================================

import {
  PropertyDef,
  PropertyType,
  EnumOption,
  PropertyBag,
  ComponentMapper,
  ComponentType,
} from 'common';
import promptAction from '@ohos.promptAction';
import { inputMethod } from '@kit.IMEKit';

/** 属性变更回调：propId → newValue */
export type PropertyChangeCallback = (propId: string, newValue: ESObject) => void;

/**
 * 动态组件工厂
 *
 * 纯展示组件：接收 propDef + propBag，根据类型渲染对应的 ArkUI 交互组件。
 * 不持有任何业务状态，变更通过 onChange 回调通知父组件 (通常是 DeviceDetailPage)。
 */
@Component
export struct ComponentFactory {
  @Prop propDef: PropertyDef = {
    id: '',
    name: '',
    type: PropertyType.STRING,
    rw: 'r',
  } as PropertyDef;
  @ObjectLink propBag: PropertyBag;
  @Prop isOnline: boolean = true;
  @Prop isPowerOn: boolean = true;
  onChange: PropertyChangeCallback = (_propId: string, _newValue: ESObject) => {};
  @Prop intCurrentValue: number = 0;
  @Prop hasIntCache: boolean = false;
  @State private intInputValue: string = '';

  aboutToAppear(): void {
    if (this.propDef.type === PropertyType.INT) {
      const raw: number = this.hasIntCache ? this.intCurrentValue : this.propBag.get<number>(this.propDef.id);
      this.intInputValue = String(raw);
    }
  }

  build() {
    Column() {
      Row() {
        Text(this.propDef.name)
          .fontSize(14)
          .fontColor('#666666')
        if (this.propDef.unit) {
          Text(` (${this.propDef.unit})`)
            .fontSize(12)
            .fontColor('#999999')
        }
        if (this.propDef.type === PropertyType.INT) {
          Blank()
          Text('当前')
            .fontSize(13)
            .fontColor('#999999')
          Text('：')
            .fontSize(13)
            .fontColor('#999999')
          Text(this.getCurrentValueText())
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor('#4A90D9')
            .margin({ right: 76 })
        }
      }
      .width('100%')
      .padding({ bottom: 4 })

      if (this.propDef.rw === 'r') {
        this.ReadOnlyDisplay()
      } else {
        this.InteractiveComponent()
      }
    }
    .width('100%')
    .padding(8)
    // 读取 @Track version 注册 ArkUI 响应式依赖
    .id(`${this.propDef.id}_v${this.propBag.version}`)
  }

  @Builder ReadOnlyDisplay() {
    Row() {
      Text(ComponentMapper.formatValue(this.propBag.get(this.propDef.id), this.propDef))
        .fontSize(20)
        .fontWeight(FontWeight.Bold)
        .fontColor(ComponentMapper.getDisplayColor(this.propDef.id, this.propBag.get(this.propDef.id)))

      if (this.propDef.unit) {
        Text(this.propDef.unit)
          .fontSize(14)
          .fontColor('#999999')
          .margin({ left: 4 })
      }
    }
    .opacity(this.isOnline ? 1 : 0.5)
  }
  // ============================================================
  // 交互组件
  // ============================================================

  /**
   * 非电源控件是否可交互
   */
  private isInteractive(def: PropertyDef): boolean {
    if (!this.isOnline) {
      return false;
    }
    // 电源开关类属性、独立模式类属性始终可操作（仅受 isOnline 限制）
    // autoMode 是灯的自动模式，与 powerState 互不锁定，可独立使用
    if (def.id === 'power' || def.id === 'powerState' || def.id === 'autoMode') {
      return true;
    }
    // 无电源属性的设备 (如传感器) 仅需在线即可交互
    if (!this.propBag.hasKey('power') && !this.propBag.hasKey('powerState')) {
      return true;
    }
    return this.isPowerOn;
  }

  private getLockedToast(): string {
    if (!this.isOnline) {
      return '设备已离线，无法操作';
    }
    return '设备未启动，无法操作';
  }

  @Builder InteractiveComponent() {
    if (this.propDef.type === PropertyType.BOOL) {
      // bool → 按动开关按钮 (始终可交互，仅受 isOnline 限制)
      this.BoolPushButton()

    } else if (this.propDef.type === PropertyType.ENUM) {
      // enum → 卡片容器选择（代替分段按钮/下拉列表）
      if (this.propDef.enumValues) {
        this.EnumCardPicker()
      }

    } else if (this.propDef.type === PropertyType.RANGE) {
      // temperature 特殊布局：左右箭头 + 中间数值（代替 Slider）
      if (this.propDef.id === 'temperature') {
        this.TemperaturePicker()
      } else {
        // range → Slider + 数值显示
        Row({ space: 12 }) {
          Slider({
            value: this.propBag.get<number>(this.propDef.id),
            min: this.propDef.min ?? 0,
            max: this.propDef.max ?? 100,
            step: this.propDef.step ?? 1,
          })
            .enabled(this.isInteractive(this.propDef))
            .opacity(this.isInteractive(this.propDef) ? 1 : 0.5)
            .onChange((value: number) => {
              const oldVal: number = this.propBag.get<number>(this.propDef.id);
              this.propBag.set(this.propDef.id, value);
              this.onChange(this.propDef.id, value);
            })
            .layoutWeight(1)

          Text(`${this.propBag.get<number>(this.propDef.id)}${this.propDef.unit ?? ''}`)
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
        }
        .onClick(() => {
          if (!this.isInteractive(this.propDef)) {
            promptAction.showToast({ message: this.getLockedToast(), duration: 2000 });
          }
        })
      }

    } else if (this.propDef.type === PropertyType.INT) {
      // int → TextInput + 确定按钮，使用 @State 避免每次输入都触发 onChange
      this.IntInput()

    } else {
      // string / float → TextInput
      Column() {
        TextInput({ text: ComponentMapper.formatValue(this.propBag.get(this.propDef.id), this.propDef) })
          .type(this.propDef.type === PropertyType.FLOAT ? InputType.Number : InputType.Normal)
          .enabled(this.isInteractive(this.propDef))
          .opacity(this.isInteractive(this.propDef) ? 1 : 0.5)
          .onChange((value: string) => {
            const converted: ESObject = this.propDef.type === PropertyType.FLOAT
              ? parseFloat(value)
              : value;
            this.propBag.set(this.propDef.id, converted);
            this.onChange(this.propDef.id, converted);
          })
      }
      .onClick(() => {
        if (!this.isInteractive(this.propDef)) {
          promptAction.showToast({ message: this.getLockedToast(), duration: 2000 });
        }
      })
    }
  }

  // ============================================================
  // 按动开关按钮
  // ============================================================

  @Builder BoolPushButton() {
    Row() {
      Button(Boolean(this.propBag.get(this.propDef.id)) ? 'ON' : 'OFF')
        .fontSize(16)
        .fontWeight(FontWeight.Medium)
        .fontColor(Boolean(this.propBag.get(this.propDef.id)) ? Color.White : '#333333')
        .backgroundColor(Boolean(this.propBag.get(this.propDef.id)) ? '#4A90D9' : '#F0F0F0')
        .borderRadius(20)
        .width(80)
        .height(40)
        .enabled(this.isInteractive(this.propDef))
        .opacity(this.isInteractive(this.propDef) ? 1 : 0.5)
        .onClick(() => {
          const oldVal: boolean = Boolean(this.propBag.get(this.propDef.id));
          const newVal: boolean = !oldVal;
          this.propBag.set(this.propDef.id, newVal);
          this.onChange(this.propDef.id, newVal);
        })
    }
    .onClick(() => {
      if (!this.isInteractive(this.propDef)) {
        promptAction.showToast({ message: this.getLockedToast(), duration: 2000 });
      }
    })
  }

  // ============================================================
  // INT 整型输入
  // ============================================================

  @Builder IntInput() {
    Row({ space: 12 }) {
      TextInput({ text: this.intInputValue, placeholder: this.getIntPlaceholder() })
        .type(InputType.Number)
        .fontSize(16)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.intInputValue ? '#333333' : '#BBBBBB')
        .backgroundColor('#F5F7FA')
        .borderRadius(8)
        .padding({ left: 12, right: 12 })
        .enabled(this.isInteractive(this.propDef))
        .opacity(this.isInteractive(this.propDef) ? 1 : 0.5)
        .layoutWeight(1)
        .onChange((value: string) => {
          this.intInputValue = value;
        })

      Button('确定')
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .fontColor(Color.White)
        .backgroundColor('#4A90D9')
        .borderRadius(8)
        .height(44)
        .width(64)
        .enabled(this.isInteractive(this.propDef) && this.intInputValue.length > 0)
        .opacity(this.isInteractive(this.propDef) && this.intInputValue.length > 0 ? 1 : 0.4)
        .onClick(() => {
          if (!this.isInteractive(this.propDef)) {
            promptAction.showToast({ message: this.getLockedToast(), duration: 2000 });
            return;
          }
          const numVal: number = parseInt(this.intInputValue);
          if (isNaN(numVal)) {
            promptAction.showToast({ message: '请输入有效数字', duration: 2000 });
            return;
          }
          if (this.propDef.min !== undefined && numVal < this.propDef.min) {
            promptAction.showToast({ message: `数值不能小于 ${this.propDef.min}`, duration: 2000 });
            return;
          }
          if (this.propDef.max !== undefined && numVal > this.propDef.max) {
            promptAction.showToast({ message: `数值不能大于 ${this.propDef.max}`, duration: 2000 });
            return;
          }
          const oldVal: number = this.propBag.get<number>(this.propDef.id);
          this.propBag.set(this.propDef.id, numVal);
          this.intInputValue = String(numVal);
          this.onChange(this.propDef.id, numVal);
          this.hideKeyboard();
        })
    }
    .width('100%')
    .padding({ top: 4 })
    .onClick(() => {
      if (!this.isInteractive(this.propDef)) {
        promptAction.showToast({ message: this.getLockedToast(), duration: 2000 });
      }
    })
  }

  private hideKeyboard(): void {
    try {
      const controller = inputMethod.getController();
      controller.stopInputSession();
    } catch (_) {
      // ignore
    }
  }

  private getIntPlaceholder(): string {
    const min: number | undefined = this.propDef.min;
    const max: number | undefined = this.propDef.max;
    if (min !== undefined && max !== undefined) {
      return `${min}～${max}`;
    }
    return '';
  }

  private getCurrentValueText(): string {
    const raw: number = this.hasIntCache ? this.intCurrentValue : this.propBag.get<number>(this.propDef.id);
    return `${raw}${this.propDef.unit ?? ''}`;
  }

  // ============================================================
  // ENUM 卡片选择器（替代分段按钮/下拉列表）
  // ============================================================

  @Builder EnumCardPicker() {
    Row({ space: 8 }) {
      ForEach(this.propDef.enumValues, (option: EnumOption, _index: number) => {
        Column() {
          if (option.icon) {
            Text(option.icon)
              .fontSize(20)
          }
          Text(option.label)
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.propBag.get<string>(this.propDef.id) === option.value ? '#4A90D9' : '#666666')
            .padding({ top: option.icon ? 4 : 0 })
        }
        .width(60)
        .padding({ top: 10, bottom: 10, left: 8, right: 8 })
        .backgroundColor(this.propBag.get<string>(this.propDef.id) === option.value ? '#E3F2FD' : '#F5F5F5')
        .borderRadius(12)
        .border({
          width: this.propBag.get<string>(this.propDef.id) === option.value ? 1.5 : 0,
          color: '#4A90D9',
          radius: 12,
        })
        .opacity(this.isInteractive(this.propDef) ? 1 : 0.5)
        .onClick(() => {
          if (!this.isInteractive(this.propDef)) {
            promptAction.showToast({ message: this.getLockedToast(), duration: 2000 });
            return;
          }
          const oldVal: string = this.propBag.get<string>(this.propDef.id);
          this.propBag.set(this.propDef.id, option.value);
          this.onChange(this.propDef.id, option.value);
        })
      }, (option: EnumOption) => `${this.propDef.id}_${option.value}`)
    }
  }

  // ============================================================
  // 温度选择器（AC 温度控制专用布局）
  // ============================================================

  @Builder TemperaturePicker() {
    Row({ space: 16 }) {
      // 左侧 "-" 按钮
      Row() {
        Button('-')
          .type(ButtonType.Circle)
          .fontSize(24)
          .width(44)
          .height(44)
          .backgroundColor('#F0F0F0')
          .fontColor('#333333')
          .enabled(this.isInteractive(this.propDef))
          .opacity(this.isInteractive(this.propDef) ? 1 : 0.5)
          .onClick(() => {
            const min: number = this.propDef.min ?? 16;
            const step: number = this.propDef.step ?? 1;
            const oldVal: number = this.propBag.get<number>(this.propDef.id);
            const newVal: number = Math.max(min, oldVal - step);
            this.propBag.set(this.propDef.id, newVal);
            this.onChange(this.propDef.id, newVal);
          })
      }
      .onClick(() => {
        if (!this.isInteractive(this.propDef)) {
          promptAction.showToast({ message: this.getLockedToast(), duration: 2000 });
        }
      })

      // 中间温度值大字
      Text(`${this.propBag.get<number>(this.propDef.id)}${this.propDef.unit ?? ''}`)
        .fontSize(42)
        .fontWeight(FontWeight.Bold)
        .fontColor(ComponentMapper.getDisplayColor(this.propDef.id, this.propBag.get(this.propDef.id)))
        .textAlign(TextAlign.Center)
        .layoutWeight(1)

      // 右侧 "+" 按钮
      Row() {
        Button('+')
          .type(ButtonType.Circle)
          .fontSize(24)
          .width(44)
          .height(44)
          .backgroundColor('#F0F0F0')
          .fontColor('#333333')
          .enabled(this.isInteractive(this.propDef))
          .opacity(this.isInteractive(this.propDef) ? 1 : 0.5)
          .onClick(() => {
            const max: number = this.propDef.max ?? 30;
            const step: number = this.propDef.step ?? 1;
            const oldVal: number = this.propBag.get<number>(this.propDef.id);
            const newVal: number = Math.min(max, oldVal + step);
            this.propBag.set(this.propDef.id, newVal);
            this.onChange(this.propDef.id, newVal);
          })
      }
      .onClick(() => {
        if (!this.isInteractive(this.propDef)) {
          promptAction.showToast({ message: this.getLockedToast(), duration: 2000 });
        }
      })
    }
    .width('100%')
    .justifyContent(FlexAlign.Center)
    .padding({ top: 8, bottom: 8 })
  }

  // ============================================================
  // 辅助方法
  // ============================================================

  /**
   * 构建 Select 组件的选项列表
   *
   * SelectOption 格式: { value: string, icon?: Resource }
   * 注：这里将当前选中值放在选项中供 Select 展示，
   *     用户点击后通过 onSelect(index) 获取选中的索引。
   */
  private buildSelectOptions(): Array<SelectOption> {
    if (!this.propDef.enumValues || this.propDef.enumValues.length === 0) {
      return [{ value: '--' }] as Array<SelectOption>;
    }

    const options: Array<SelectOption> = [];
    for (const opt of this.propDef.enumValues) {
      const selectOpt: SelectOption = {
        value: opt.icon ? `${opt.icon} ${opt.label}` : opt.label,
      } as SelectOption;
      options.push(selectOpt);
    }
    return options;
  }
}
