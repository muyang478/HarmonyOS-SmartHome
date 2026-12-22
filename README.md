# SmartHome · 基于 HarmonyOS 的智能家居控制系统

SmartHome 以 HarmonyOS 应用为控制中心。手机通过蓝牙为设备配置网络，通过局域网网关读取状态、发送指令，并用 ArkUI 根据物模型生成控制面板。新增设备时，可以复用现有配网、状态同步和控件代码。

[快速启动](#在本机运行) · [手机与硬件部署](docs/setup.md) · [鸿蒙应用架构](#鸿蒙应用架构) · [二次开发规范](#二次开发规范) · [扩展示例](#接入智能窗帘示例) · [测试清单](#测试与验收)

> **升级提示**　网关和所有 ESP32 固件请配套更新。旧版明文消息不再接收。升级、令牌中继、Git 提交前检查及打包命令见[安全配置与发布检查](SECURITY.md)。

## 功能与设备

| 设备类型 | 鸿蒙端可查看或控制的内容 | 服务 ID |
| --- | --- | --- |
| [智能灯](software/SmartHome/entry/src/main/resources/rawfile/tsl/light.json) | 手动开关、自动模式、人体感应状态 | `set_power`、`set_auto_mode` |
| [门控模型](software/SmartHome/entry/src/main/resources/rawfile/tsl/door.json) | 查看开合状态、控制舵机开关门 | `set_door` |
| [空调模型](software/SmartHome/entry/src/main/resources/rawfile/tsl/air_conditioner.json) | 电源、模式、设定温度、风速和摆风 | `set_ac` |
| [温湿度传感器](software/SmartHome/entry/src/main/resources/rawfile/tsl/temp_humidity.json) | 查看温度和相对湿度，设置 2 至 3600 秒的上报间隔 | `set_temprh` |

- **首次接入**：在网关配置页选择 HTTPS，输入网关 IP 和端口 3443。进入添加设备页，授权蓝牙并选择待配网设备。手机通过 BLE 写入网络参数，设备联网后在网关登记。
- **日常控制**：首页展示设备和在线状态，详情页按属性生成控件。桌面卡片提供设备概览，Web 控制台可用于跨端联调。
- **可选云端访问**：源码包含华为云 IoTDA 桥接、设备影子查询和指令下发。默认部署仅启动局域网服务。云端依赖独立配置和受保护的令牌中继，详见[云端接入说明](docs/protocol.md#可选云服务)。

## 系统架构

用 HarmonyOS 手机给 ESP32 设备配网，在手机或浏览器里查看温湿度、控制灯光、门控舵机与空调模型。局域网模式下，Node.js 网关负责转发指令和缓存设备状态，无需云账号。

```mermaid
flowchart LR
    A[HarmonyOS App] -->|BLE 配网| D[ESP32]
    A <-->|HTTPS / WSS| G[Node.js 网关]
    W[Web 控制台] <-->|HTTP / WS 或 HTTPS / WSS| G
    G <-->|MQTTS| M[Mosquitto]
    M <-->|MQTTS| D
```

### 一条控制指令如何生效

以调整温湿度传感器的上报间隔为例。手机将间隔设为 30 秒后，详情页根据属性 `reportInterval` 找到服务 `set_temprh`。以下为解密后的业务字段示意，省略传输层和消息信封。

```mermaid
sequenceDiagram
    participant App as HarmonyOS 应用
    participant GW as 网关
    participant ESP as ESP32
    App->>GW: POST /api/v1/devices/{deviceId}/action
    GW->>ESP: MQTT cmd · set_temprh · report_interval = 30
    ESP->>ESP: 校验范围并调整采集周期
    ESP-->>GW: MQTT state · report_interval = 30
    GW-->>App: DEVICE_STATE_CHANGED · reportInterval = 30
    App->>App: 更新 PropertyBag 与详情页
```

手机向网关提交的 JSON 如下。

```json
{
  "action": "set_temprh",
  "params": { "reportInterval": 30 }
}
```

详情页可以先显示用户刚设置的值。确认设备实际执行结果时，应检查设备回报的状态。若页面显示新值但设备行为没有变化，依次检查 HTTP 请求、网关字段转换、设备对 `cmd` 的处理和 `state` 回报。完整接口列表见[接口与消息流](docs/protocol.md)。

## 在本机运行

> 如果计划直接接入手机或 ESP32，请先按[局域网部署指南](docs/setup.md)指定网关 IP。下面的默认命令适合仅在电脑上预览 Web 控制台。

准备 Docker Compose v2、Python 3.9+ 和 OpenSSL 1.1.1+，在项目根目录执行以下命令。首次启动需要下载镜像与 npm 依赖。

```sh
python tools/setup_tls.py
docker compose -f gateway/v1_virtual/docker-compose.yml up -d --build
```

打开 [Web 控制台](http://127.0.0.1:3000/) 或访问 [健康检查](http://127.0.0.1:3000/api/v1/health)。看到 `"message":"ok"` 表示 HTTP 服务已启动。设备缓存为空时，列表会显示离线示例门控 `door_01`。确认 MQTT 是否连通请查看网关日志。

```sh
docker compose -f gateway/v1_virtual/docker-compose.yml logs --tail 50 bridge-server mosquitto
docker compose -f gateway/v1_virtual/docker-compose.yml down
```

**网络边界**：默认仅监听本机，MQTT 允许匿名连接，控制接口没有用户鉴权。请在隔离的开发网络使用，勿映射到公网。

## 代码导航

| 目录 | 内容 |
| --- | --- |
| [hardware](hardware/) | 四套 Arduino 固件，涵盖 BLE 配网、MQTT 收发与外设控制 |
| [gateway/v1_virtual](gateway/v1_virtual/) | Mosquitto、Node.js 网关、可选的 IoTDA 桥接和令牌中继 |
| [software/SmartHome](software/SmartHome/) | HarmonyOS 工程，common 提供通信和物模型，entry 提供页面与桌面卡片 |
| [software/web](software/web/) | 网关直接托管的静态页面，无需前端构建 |

[接口与消息流](docs/protocol.md)介绍设备如何注册、上报状态和接收指令。

## 鸿蒙应用架构

用 DevEco Studio 打开 [software/SmartHome](software/SmartHome/)，同步依赖并在本机配置签名。工程使用 ArkTS 和 ArkUI，目标为 HarmonyOS 6.0.0（API 20），最低兼容 HarmonyOS 5.0.1（API 13）。涉及 BLE、证书和桌面卡片的功能需要在支持对应能力的设备上验证。

应用采用 MVVM 分层。`entry` 承载页面、交互状态和应用生命周期，`common` 提供可复用的设备模型与通信能力。排查问题时可以按下表定位。

| 要处理的问题 | 代码入口 | 职责 |
| --- | --- | --- |
| 启动后找不到设备模型 | [EntryAbility](software/SmartHome/entry/src/main/ets/entryability/EntryAbility.ets)、[物模型模块](software/SmartHome/common/src/main/ets/thingmodel/) | 启动时读取 TSL 文件，解析并按设备类型注册 |
| 能扫描但无法完成配网 | [BLEViewModel](software/SmartHome/entry/src/main/ets/viewmodel/BLEViewModel.ets)、[BLE 模块](software/SmartHome/common/src/main/ets/ble/) | 扫描、GATT 连接、写入参数、处理通知与注册 |
| 列表与详情状态不同步 | [DeviceViewModel](software/SmartHome/entry/src/main/ets/viewmodel/DeviceViewModel.ets)、[PropertyBag](software/SmartHome/common/src/main/ets/thingmodel/PropertyBag.ets) | 管理设备实例、在线状态和各设备的属性快照 |
| 控件不显示或无法下发 | [DeviceDetailPage](software/SmartHome/entry/src/main/ets/pages/DeviceDetailPage.ets)、[ComponentFactory](software/SmartHome/entry/src/main/ets/components/ComponentFactory.ets) | 对属性分组、渲染控件、查找匹配的服务并提交参数 |
| 接口、推送或证书异常 | [网络模块](software/SmartHome/common/src/main/ets/network/)、[安全模块](software/SmartHome/common/src/main/ets/security/) | 封装 HTTP、WebSocket、云端调用、证书加载和密钥管理 |
| 设备信息持久化或桌面展示 | [数据仓库](software/SmartHome/common/src/main/ets/repository/)、[WidgetCard](software/SmartHome/entry/src/main/ets/widget/pages/WidgetCard.ets) | 维护本地数据和偏好，展示设备概览 |

**局域网同步**使用设备列表和 WebSocket。连接后处理 `INITIAL_SYNC`，随后按 `DEVICE_STATE_CHANGED`、`DEVICE_STATUS_CHANGED`、`DEVICE_REGISTERED`、`DEVICE_REMOVED` 等事件更新数据。在线状态与属性值分开维护，缓存中的最后一次读数不能证明设备当前在线。

**云端同步**由 [CloudNetworkDetector](software/SmartHome/common/src/main/ets/network/CloudNetworkDetector.ets) 与 ViewModel 协调。进入云端活动模式后，当前实现按 3 秒间隔轮询设备影子。[CloudApiService](software/SmartHome/common/src/main/ets/network/CloudApiService.ets) 将影子属性转成应用使用的字段名，复用同一套详情页。扩展时要在退出该模式后停止轮询，避免重复刷新。

## 二次开发规范

### 先确定改动范围

| 需求 | 至少需要检查的部分 |
| --- | --- |
| 为现有设备增加只读测量值 | 固件状态上报、网关上行映射、TSL 只读属性、数值单位与空值显示 |
| 增加可写参数 | 在上项基础上增加服务参数、网关下行映射、固件校验与应答 |
| 新增一类设备 | 还要接入 BLE 名称识别、设备 ID 推断、模型加载、首页卡片和 Web 注册 |
| 新增一种交互控件 | 检查属性类型、解析器、分组、控件工厂、回调和状态回显 |
| 新增 App 页面 | 在 [main_pages.json](software/SmartHome/entry/src/main/resources/base/profile/main_pages.json) 注册路由，复用 ViewModel 管理状态，页面退出时释放订阅 |
| 支持新的云端产品 | 同步产品 ID、服务 ID、指令参数、设备影子字段及云端测试 |

### 物模型与界面

物模型（TSL）是描述一类设备的 JSON 文件。同类设备共享定义，每台设备使用独立的 `deviceId` 和属性快照。新模型按以下约定编写。

1. 在 [rawfile/tsl](software/SmartHome/entry/src/main/resources/rawfile/tsl/) 下创建与 `deviceType` 同名的 JSON，提供 `name`、`version`、`properties`、`services` 和 `events`。在 `EntryAbility.loadThingModels()` 的 `tslFiles` 中显式加入路径。重复注册同一个类型会覆盖原模型。
2. 只读属性标记为 `"rw": "r"`，可写属性标记为 `"rw": "rw"`。数值属性注明单位、上下限和步长，枚举使用稳定的值与独立的显示文案。扩展前在 [ComponentMapper](software/SmartHome/common/src/main/ets/thingmodel/ComponentMapper.ets) 和控件工厂中核对现有类型支持。
3. 可写属性的 `id` 要与目标服务的 `params[].id` 一致。[DeviceDetailHelper](software/SmartHome/common/src/main/ets/thingmodel/DeviceDetailHelper.ets) 按参数 ID 查找服务。避免多个服务争用同一属性，否则通用控件可能调用错误的动作。
4. 详情页默认只提交本次变化的一个属性。若设备要求多个参数同时到齐，应增加组合表单或在下发前显式组装并校验完整参数。不要假定声明多个必填参数后页面会自动补齐。
5. 新增属性类型时同步更新 `ThingModelTypes`、`ThingModelParser`、`ComponentMapper`、`DeviceDetailHelper` 和 `ComponentFactory`。优先复用已有布尔开关、枚举选项、范围滑条和只读展示。

### 通信与兼容性

| 字段 | 约定 | 示例 |
| --- | --- | --- |
| `deviceType` | 小写英文，用下划线分词，同一型号在各端保持一致 | `temp_humidity` |
| `deviceId` | 每台设备唯一且稳定，前缀能被网关和 App 识别 | `temp_humidity_a1b2` |
| 服务 ID 与 `action` | 使用同一动作名，保持已发布的拼写 | `set_temprh` |
| HTTP、WebSocket、TSL 属性 | 使用小驼峰命名 | `reportInterval` |
| MQTT 业务字段 | 使用下划线命名，上下行分别映射 | `report_interval` |

- **设备识别**：BLE 广播使用 `SmartHome_<类型代号>_<四位后缀>`。新代号加入 [BLEProvisioner](software/SmartHome/common/src/main/ets/ble/BLEProvisioner.ets) 的 `DEVICE_TYPE_MAP`。固件与 [BLECharacteristics](software/SmartHome/common/src/main/ets/ble/BLECharacteristics.ets) 中的服务和特征 UUID 应一致。注册前检查 ID 冲突，避免不同设备共用记录。
- **网关转换**：在 [server.js](gateway/v1_virtual/bridge-server/server.js) 中分别检查 `inferDeviceType`、`stateSnakeToCamel` 和 `paramsCamelToSnake`。字段名之外还要核对值类型，例如门控上报的 `open` 和 `close` 在 App 中对应布尔值。
- **命令应答**：设备订阅 `smarthome/device/{deviceId}/cmd`，向同前缀的 `state` 和 `status` 上报。处理命令后，将收到的 `msg_id` 填入应答的 `reply_to_msg_id`，使网关能匹配并发请求。非法值应返回明确错误并保留原状态。
- **分层与兼容**：页面通过 ViewModel 发起操作，网络调用放到 `common/network`，跨模块公共符号从 [common 入口](software/SmartHome/common/src/main/ets/Index.ets) 导出。优先新增可选字段。修改既有字段语义时，更新模型版本、兼容旧报文并补充迁移说明。
- **安全要求**：在网关和固件校验参数，避免只依赖 UI 限制。不得提交签名材料、真实网络配置或设备密钥，日志中不要打印配网明文和令牌。沿用已有的 TLS 与设备密钥流程。

## 接入智能窗帘示例

以下示例演示如何增加一个可调开合度的设备类型。当前发布包包含前述四类设备，窗帘需要自行实现固件与各端适配。

**第一步，定义模型。** 新建 `entry/src/main/resources/rawfile/tsl/curtain.json`，约定 0 表示全关、100 表示全开，单位为百分比。

```json
{
  "deviceType": "curtain",
  "name": "智能窗帘",
  "version": "1.0.0",
  "properties": [
    {
      "id": "openPercent", "name": "开合度", "type": "range",
      "rw": "rw", "min": 0, "max": 100, "step": 1, "unit": "%"
    }
  ],
  "services": [
    {
      "id": "set_curtain", "name": "调节开合度",
      "params": [
        {
          "id": "openPercent", "type": "range", "required": true,
          "min": 0, "max": 100, "step": 1, "unit": "%"
        }
      ]
    }
  ],
  "events": []
}
```

**第二步，接入各端。** 按下表逐项检查，已有的范围滑条可以复用。

| 位置 | 改动 |
| --- | --- |
| ESP32 | 广播 `SmartHome_Curtain_A1B2`，接收 `set_curtain`，校验 `open_percent` 并回报实际开合度 |
| 鸿蒙配网与启动 | 加入 `Curtain → curtain` 映射和 `tsl/curtain.json` 加载路径，在 DeviceViewModel 的设备类型推断中识别 `curtain_` |
| 网关 | 识别 `curtain_` 前缀，在上行映射中加入 `curtain: { open_percent: 'openPercent' }`，在下行映射中加入 `set_curtain: { openPercent: 'open_percent' }` |
| 鸿蒙展示 | 检查 DeviceScanPage、Index 和 DeviceCard 的名称、图标和颜色分支，再验证详情页滑条 |
| Web 控制台 | 在 [app.js](software/web/js/app.js) 中通过 `DeviceRegistry.register('curtain', ...)` 注册渲染和操作逻辑 |
| 可选云端 | 在 [iotda-gateway.js](gateway/v1_virtual/bridge-server/iotda-gateway.js) 添加产品和服务映射，在 CloudApiService 中同步服务 ID 与设备类型识别 |

**第三步，验证回路。** 对已注册且在线的测试设备发送以下请求。将路径中的设备 ID 换成实际值。命令使用本机调试端口。

```sh
curl -X POST http://127.0.0.1:3000/api/v1/devices/curtain_a1b2/action \
  -H 'Content-Type: application/json' \
  -d '{"action":"set_curtain","params":{"openPercent":60}}'
```

预期固件收到 `open_percent = 60`，设备完成动作后上报实际值，App 和 Web 最终显示一致。再测试 0、100、越界值 101 和离线场景。越界请求应被拒绝，离线设备不应显示执行成功。

## 测试与验收

提交扩展前，按影响范围完成以下检查，并在变更说明中记录测试环境、验证结果和未覆盖项。

- [ ] 在 DevEco Studio 运行 [本地单元测试](software/SmartHome/entry/src/test/)，新增用例加入对应的 `List.test.ets`。模型变更重点覆盖解析、注册、属性分组和服务匹配。
- [ ] 使用[设备侧测试](software/SmartHome/entry/src/ohosTest/)验证权限拒绝、BLE 连接失败和重新配网。确认多台同型号设备互不覆盖。
- [ ] 验证指令成功、参数错误、应答超时、设备离线、网关重启和 WebSocket 重连后的状态恢复。
- [ ] 用原有设备回归测试，确认新增字段缺失时旧设备仍可使用。若改动云端，检查模式切换、影子字段转换和轮询停止。
- [ ] 同步更新模型、[接口说明](docs/protocol.md)和示例，检查提交内容中没有本机配置、证书或运行数据。

### Node.js 测试

安装 Node.js 22 和 npm，在项目根目录执行以下命令。HTTP 测试无需连接真实设备，云服务测试使用模拟响应。

```sh
cd gateway/v1_virtual/bridge-server
npm ci
npm test
cd ../cloud-backend
npm ci
npm test
```

## 共创者

[@zhaqian21](https://github.com/zhaqian21)

## 许可

项目代码采用 [MIT 许可证](LICENSE)。第三方库和资源保留各自的许可条款。
