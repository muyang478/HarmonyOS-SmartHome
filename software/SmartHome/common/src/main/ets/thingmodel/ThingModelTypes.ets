// ============================================================
// common/thingmodel/ThingModelTypes.ets
// 物模型引擎 —— TSL 数据结构定义
//

// ============================================================

/**
 * 属性值类型枚举
 *
 * 每种类型对应一个 ArkUI 原生组件:
 *   bool   → Toggle (滑动开关)
 *   enum   → Select / 分段按钮组
 *   range  → Slider + 数值标签
 *   int    → Stepper (步进器)
 *   float  → TextInput (type: Number)
 *   string → TextInput
 */
export enum PropertyType {
  BOOL   = 'bool',
  ENUM   = 'enum',
  RANGE  = 'range',
  INT    = 'int',
  FLOAT  = 'float',
  STRING = 'string',
}

/**
 * 属性读写权限
 *   'r'  = 只读 (ReadOnly)   → 纯展示 (如传感器数值、PIR 检测状态)
 *   'rw' = 可读写 (ReadWrite) → 可交互组件
 */
export type PropertyRW = 'r' | 'rw';

/**
 * 枚举选项
 *
 * 用于 enum 类型属性的可选值定义。
 * 示例: { value: "cool", label: "制冷", icon: "❄️" }
 */
export interface EnumOption {
  /** 枚举值 (传输协议中使用), 如 "cool" */
  value: string;
  /** 显示文本 (UI 展示), 如 "制冷" */
  label: string;
  /** 可选图标字符 */
  icon?: string;
}

/**
 * 单个属性定义
 *
 * 描述设备的一个可控制或可观测属性，是物模型的最小粒度单元。
 * 根据 type 不同，附加不同的约束字段 (enumValues / min-max / unit 等)。
 */
export interface PropertyDef {
  /** 属性标识 (camelCase)，如 "powerState"、"autoMode"、"temperature" */
  id: string;
  /** 显示名称 (中文)，如 "开关"、"模式"、"温度" */
  name: string;
  /** 属性值类型 (决定 UI 组件形态) */
  type: PropertyType;
  /** 读写权限 (只读属性仅展示，不可交互) */
  rw: PropertyRW;
  /** 默认值 (设备首次上线或状态未知时的 fallback) */
  defaultValue?: ESObject;

  // --- 枚举 (enum) 专属字段 ---
  /** 枚举选项列表 (仅 type=enum 时有效) */
  enumValues?: EnumOption[];

  // --- 范围 (range) / 整数 (int) / 浮点 (float) 专属字段 ---
  /** 最小值 */
  min?: number;
  /** 最大值 */
  max?: number;
  /** 步长 (Slider / Stepper 每次变化的幅度) */
  step?: number;
  /** 单位，如 "°C"、"%"、"°" */
  unit?: string;

  // --- 字符串 (string) 专属字段 ---
  /** 最大长度 (仅 type=string 时有效) */
  maxLength?: number;
  /** 正则校验模式 (仅 type=string 时有效) */
  pattern?: string;

  /**
   * 强制使用分段按钮渲染（仅 type=enum 时有效）
   *
   * 当 enum 选项数超过 SEGMENT_MAX_OPTIONS(3) 时，默认使用 Select 下拉。
   * 设置此字段为 true 可强制使用分段按钮组，适用于选项较多但仍需独立按钮的场景（如 AC 模式选择）。
   */
  forceSegment?: boolean;
}

/**
 * 服务参数定义
 *
 * 描述服务 (action) 调用时所需传入的参数结构。
 * 与 PropertyDef 共享大部分字段，但语义上是"调用参数"而非"设备属性"。
 */
export interface ParamDef {
  /** 参数名 (camelCase)，如 "powerState"、"mode"、"temperature" */
  id: string;
  /** 参数类型 (与 PropertyType 共用枚举) */
  type: PropertyType;
  /** 是否必填 */
  required: boolean;
  /** 默认值 */
  defaultValue?: ESObject;
  /** 最小值 (range / int / float) */
  min?: number;
  /** 最大值 (range / int / float) */
  max?: number;
  /** 步长 */
  step?: number;
  /** 单位 */
  unit?: string;
  /** 枚举选项 (enum 类型) */
  enumValues?: EnumOption[];
}

/**
 * 服务定义 (对应 MQTT action / HTTP action 字段)
 *
 * 一个服务代表设备可执行的某个操作 (如 set_power、set_ac)。
 * App 通过 ServiceInvoker 调用服务，传入参数，由网关转发至设备。
 */
export interface ServiceDef {
  /** 服务/动作标识，如 "set_power"、"set_ac"、"set_door" */
  id: string;
  /** 显示名称，如 "开关控制"、"空调控制" */
  name: string;
  /** 描述说明 (服务用途简述) */
  desc: string;
  /** 输入参数定义列表 */
  params: ParamDef[];
}

/**
 * 事件字段定义
 *
 * 描述 WSS 推送事件中携带的单个字段。
 */
export interface EventFieldDef {
  /** 字段名 (camelCase)，如 "powerState"、"temperature" */
  id: string;
  /** 字段类型 */
  type: PropertyType;
  /** 字段描述 */
  desc: string;
}

/**
 * 事件定义 (对应 WSS eventType)
 *
 * 网关通过 WSS 推送的设备事件 (状态变更、上下线等)。
 * 每种事件携带一组字段，App 根据 fields 定义解析并更新 PropertyBag。
 */
export interface EventDef {
  /** 事件标识，如 "DEVICE_STATE_CHANGED"、"DEVICE_STATUS_CHANGED" */
  id: string;
  /** 事件名称 (中文) */
  name: string;
  /** 事件携带的字段定义列表 */
  fields: EventFieldDef[];
}

/**
 * 物模型完整定义 (一份 TSL = 一种设备类型)
 *
 * 物模型 (Thing Specification Language) 描述了一种设备类型完整的
 * 属性-服务-事件三元组，是 ComponentFactory 动态渲染 UI 的数据源。
 *
 * 一份 TSL JSON 文件对应一个 ThingModelDef 实例。
 */
export interface ThingModelDef {
  /**
   * 设备类型标识 (全小写 + 下划线)
   *
   * 必须与网关 deviceType 枚举一致:
   *   light、door、air_conditioner、temp_humidity
   */
  deviceType: string;
  /** 设备中文名称，如 "智能灯"、"智能空调" */
  name: string;
  /** 图标字符 (emoji)，如 "💡"、"❄️" */
  icon: string;
  /** TSL 版本号 (语义化版本)，如 "1.0.0" */
  version: string;
  /** 属性定义列表 (设备可控制/可观测属性) */
  properties: PropertyDef[];
  /** 服务定义列表 (设备可执行的操作/动作) */
  services: ServiceDef[];
  /** 事件定义列表 (WSS 推送事件) */
  events: EventDef[];
}
