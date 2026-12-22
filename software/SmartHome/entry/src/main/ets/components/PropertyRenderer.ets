// ============================================================
// entry/components/PropertyRenderer.ets
// 单个属性渲染器 — 根据 ComponentMapper 分派到对应 @Builder
//

//
// 与 ComponentFactory 的区别:
//   - ComponentFactory 使用内联 if/else 链分派
//   - PropertyRenderer 委托 ComponentMapper.getComponentType() 分派
//   - 每个属性类型有独立的 @Builder 方法，便于单独复用
//
// 使用方式:
//   PropertyRenderer({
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

/** 属性变更回调：propId → newValue, oldValue (用于失败回滚) */
export type PropertyChangeCallback = (propId: string, newValue: ESObject, oldValue?: ESObject) => void;

/**
 * 单个属性渲染器
 *
 * @Component 结构体，接收 propDef + propBag，根据 ComponentMapper 分派到
 * 对应的 @Builder 方法渲染交互组件或只读展示。
 */
@Component
export struct PropertyRenderer {
  @Prop propDef: PropertyDef = {
    id: '',
    name: '',
    type: PropertyType.STRING,
    rw: 'r',
  } as PropertyDef;
  @ObjectLink propBag: PropertyBag;
  onChange: PropertyChangeCallback = (_propId: string, _newValue: ESObject, _oldValue?: ESObject) => {};

  build() {
    Column() {
      // 属性标签行
      Row() {
        Text(this.propDef.name)
          .fontSize(14)
          .fontColor('#666666')
        if (this.propDef.unit) {
          Text(` (${this.propDef.unit})`)
            .fontSize(12)
            .fontColor('#999999')
        }
      }
      .width('100%')
      .padding({ bottom: 4 })

      // 根据 ComponentMapper 分派
      switch (ComponentMapper.getComponentType(this.propDef)) {
        case ComponentType.TOGGLE:
          this.ToggleWidget();
          break;
        case ComponentType.SEGMENT:
          this.SegmentWidget();
          break;
        case ComponentType.SELECT:
          this.SelectWidget();
          break;
        case ComponentType.SLIDER:
          this.SliderWidget();
          break;
        case ComponentType.STEPPER:
          this.StepperWidget();
          break;
        case ComponentType.TEXT_INPUT:
          this.TextInputWidget();
          break;
        default:
          this.ReadOnlyDisplay();
          break;
      }
    }
    .width('100%')
    .padding(8)
    // 读取 @Track version 注册 ArkUI 响应式依赖
    .id(`${this.propDef.id}_v${this.propBag.version}`)
  }

  // ============================================================
  // 只读展示
  // ============================================================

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
  }

  // ============================================================
  // bool → Toggle
  // ============================================================

  @Builder ToggleWidget() {
    Toggle({ type: ToggleType.Switch, isOn: this.propBag.get<boolean>(this.propDef.id) })
      .onChange((isOn: boolean) => {
        const oldVal: boolean = this.propBag.get<boolean>(this.propDef.id);
        this.propBag.set(this.propDef.id, isOn);
        this.onChange(this.propDef.id, isOn, oldVal);
      })
  }

  // ============================================================
  // enum (≤3) → 分段按钮组
  // ============================================================

  @Builder SegmentWidget() {
    if (this.propDef.enumValues) {
      Row({ space: 8 }) {
        ForEach(this.propDef.enumValues, (option: EnumOption, _index: number) => {
          Button(option.icon ? `${option.icon} ${option.label}` : option.label)
            .type(this.propBag.get<string>(this.propDef.id) === option.value
              ? ButtonType.Capsule : ButtonType.Normal)
            .fontSize(14)
            .onClick(() => {
              const oldVal: string = this.propBag.get<string>(this.propDef.id);
              this.propBag.set(this.propDef.id, option.value);
              this.onChange(this.propDef.id, option.value, oldVal);
            })
        }, (option: EnumOption) => option.value)
      }
    }
  }

  // ============================================================
  // enum (>3) → Select 下拉
  // ============================================================

  @Builder SelectWidget() {
    Select(this.buildSelectOptions())
      .onSelect((index: number) => {
        if (this.propDef.enumValues && index < this.propDef.enumValues.length) {
          const val: string = this.propDef.enumValues[index].value;
          const oldVal: string = this.propBag.get<string>(this.propDef.id);
          this.propBag.set(this.propDef.id, val);
          this.onChange(this.propDef.id, val, oldVal);
        }
      })
  }

  // ============================================================
  // range → Slider + 数值显示
  // ============================================================

  @Builder SliderWidget() {
    Row({ space: 12 }) {
      Slider({
        value: this.propBag.get<number>(this.propDef.id),
        min: this.propDef.min ?? 0,
        max: this.propDef.max ?? 100,
        step: this.propDef.step ?? 1,
      })
        .onChange((value: number) => {
          const oldVal: number = this.propBag.get<number>(this.propDef.id);
          this.propBag.set(this.propDef.id, value);
          this.onChange(this.propDef.id, value, oldVal);
        })
        .layoutWeight(1)

      Text(`${this.propBag.get<number>(this.propDef.id)}${this.propDef.unit ?? ''}`)
        .fontSize(18)
        .fontWeight(FontWeight.Bold)
    }
  }

  // ============================================================
  // int → TextInput (Number)
  // ============================================================

  @Builder StepperWidget() {
    TextInput({
      text: `${this.propBag.get<number>(this.propDef.id)}`,
    })
      .type(InputType.Number)
      .onChange((value: string) => {
        const numVal: number = parseInt(value);
        if (!isNaN(numVal)) {
          const oldVal: number = this.propBag.get<number>(this.propDef.id);
          this.propBag.set(this.propDef.id, numVal);
          this.onChange(this.propDef.id, numVal, oldVal);
        }
      })
  }

  // ============================================================
  // string / float → TextInput
  // ============================================================

  @Builder TextInputWidget() {
    TextInput({ text: ComponentMapper.formatValue(this.propBag.get(this.propDef.id), this.propDef) })
      .type(this.propDef.type === PropertyType.FLOAT ? InputType.Number : InputType.Normal)
      .onChange((value: string) => {
        const converted: ESObject = this.propDef.type === PropertyType.FLOAT
          ? parseFloat(value)
          : value;
        const oldVal: ESObject = this.propBag.get(this.propDef.id);
        this.propBag.set(this.propDef.id, converted);
        this.onChange(this.propDef.id, converted, oldVal);
      })
  }

  // ============================================================
  // 辅助方法
  // ============================================================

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
