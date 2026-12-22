# 接口与消息流

本文面向 HarmonyOS、Web、网关和 ESP32 开发者，描述公开版[网关实现](../gateway/v1_virtual/bridge-server/server.js)的实际行为。首次运行请先完成[局域网部署](setup.md)。示例设备 ID 为虚构值，请替换为已配网的测试设备。

[控制示例](#1-追踪一次控制请求) · [HTTP](#2-http-接口) · [设备参数](#3-设备动作与字段映射) · [WebSocket](#4-websocket-实时同步) · [MQTT](#5-mqtt-消息与应答) · [BLE](#6-蓝牙配网与注册) · [联调排障](#7-联调与故障定位) · [云服务](#可选云服务)

| 调用方 | 连接入口 | 用途 |
| --- | --- | --- |
| 网关本机 | `http://127.0.0.1:3000`、`ws://127.0.0.1:3000/api/v1/ws` | Web 控制台与本机调试 |
| 局域网客户端 | `https://<网关IP>:3443`、`wss://<网关IP>:3443/api/v1/ws` | 查询、控制与实时推送 |
| ESP32 | `mqtts://<网关IP>:8883` | 接收指令、上报状态和在线信息 |
| 手机与待配网设备 | BLE GATT | 首次写入 Wi-Fi 参数、网关 IP 和设备密钥 |

> 当前网关控制接口没有用户鉴权，Broker 允许匿名连接。仅在隔离测试网络中使用。示例中的 MQTT JSON 展示业务内容，实际传输格式见第 5 节。不要将配网消息、设备密钥或未脱敏日志提交到公开仓库。

## 1. 追踪一次控制请求

以温湿度设备为例，将上报间隔改为 30 秒。先读取当前设置并记下原值，以便测试后恢复。以下命令适用于网关本机的 Bash，在 PowerShell 中可使用后面的等价命令。

```sh
curl -sS http://127.0.0.1:3000/api/v1/devices
curl -i -X POST http://127.0.0.1:3000/api/v1/devices/temp_humidity_a1b2/action \
  -H 'Content-Type: application/json' \
  -d '{"action":"set_temprh","params":{"reportInterval":30}}'
```

```powershell
$base = 'http://127.0.0.1:3000/api/v1/devices'
(Invoke-RestMethod -Uri $base).data.list
$body = @{ action = 'set_temprh'; params = @{ reportInterval = 30 } } | ConvertTo-Json
Invoke-RestMethod -Uri "$base/temp_humidity_a1b2/action" -Method Post -ContentType 'application/json' -Body $body
```

```mermaid
sequenceDiagram
    participant C as App 或 Web
    participant G as 网关
    participant B as Mosquitto
    participant D as ESP32
    C->>G: POST action，reportInterval = 30
    G->>B: cmd，msg_id = gw_demo_1
    B->>D: set_temprh，report_interval = 30
    D->>D: 校验并应用新间隔
    D-->>B: state，reply_to_msg_id = gw_demo_1
    B-->>G: 转发设备应答
    G->>G: 合并缓存并匹配等待中的请求
    par 两条独立的客户端消息
        G-->>C: HTTP 200，返回合并后的状态
    and
        G-->>C: WebSocket DEVICE_STATE_CHANGED
    end
```

**网关发给设备的业务内容**中，`msg_id` 由网关分配。下面使用简化的关联 ID。

```json
{
  "msg_id": "gw_demo_1",
  "action": "set_temprh",
  "params": { "report_interval": 30 }
}
```

**设备在同一设备的 `state` 主题应答**，将命令 ID 原样写入 `reply_to_msg_id`。

```json
{
  "reply_to_msg_id": "gw_demo_1",
  "code": 200,
  "msg": "success",
  "timestamp": 42000,
  "state": { "temperature": 23.5, "humidity": 56, "report_interval": 30 }
}
```

**HTTP 成功响应**使用 App 字段名。客户端应以本次 HTTP 响应判断命令结果。实时推送也会由周期上报触发，不能单独证明某条命令成功。

```json
{
  "code": 200,
  "message": "指令执行成功",
  "timestamp": 1800000000000,
  "data": {
    "deviceId": "temp_humidity_a1b2",
    "state": { "temperature": 23.5, "humidity": 56, "reportInterval": 30 }
  }
}
```

## 2. HTTP 接口

下表路径均相对于 `/api/v1`。带请求体时使用 `Content-Type: application/json`。`{deviceId}` 是设备实例 ID，取自列表或注册结果。请对路径参数进行 URL 编码。响应通常包含 `code`、`message`、`timestamp` 和 `data`。健康检查没有 `data`，下表中的业务错误通常返回 `data: null`。

| 方法与路径 | 输入 | 成功结果 | 常见失败 |
| --- | --- | --- | --- |
| `GET /health` | 无 | 200，`message` 为 `ok` | 无法连接时检查地址、端口和 TLS |
| `GET /devices` | 无 | 200，`data.total` 和 `data.list` | 列表为缓存快照，可能含离线设备 |
| `POST /devices/register` | 设备信息与密钥 | 201，`data.deviceId`、`data.registeredAt` | 400，缺少必填项或密钥长度错误 |
| `POST /devices/{deviceId}/action` | `action`、`params` | 200，`data.deviceId`、`data.state` | 400 缺少动作，504 超时或设备返回失败 |
| `DELETE /devices/{deviceId}` | 无 | 200，移除缓存和密钥，屏蔽设备上报 | 404，缓存中没有该设备 |
| `POST /devices/{deviceId}/restore` | 无 | 200，解除屏蔽 | 404，设备不在屏蔽列表中 |

### 列表与状态

`data.list[]` 和 WebSocket 首次同步的设备项采用相同结构。

```json
{
  "deviceId": "temp_humidity_a1b2",
  "deviceType": "temp_humidity",
  "online": true,
  "lastUpdateTime": 42000,
  "state": { "temperature": 23.5, "humidity": 56, "reportInterval": 30 }
}
```

- 设备缓存为空时，HTTP 列表会补入离线示例 `door_01`，WebSocket 初始快照则返回空数组。不要用该示例验证硬件连接。
- HTTP 顶层 `timestamp` 是网关生成的 Unix 毫秒时间，注册响应的 `registeredAt` 为 ISO 8601 字符串。设备项的 `lastUpdateTime` 和推送的 `updateTime` 可能直接来自固件。例如温湿度固件使用开机后的 `millis()`，设备重启后会重新计时。不要将其统一转换成日历时间或用于跨设备排序。

### 注册、删除与恢复

| 注册字段 | 要求 | 说明 |
| --- | --- | --- |
| `deviceId` | 必填 | 与 BLE 下发的 `device_id`、MQTT 主题中的 ID 一致 |
| `deviceType` | 必填 | 使用第 3 节中的类型标识 |
| `aesKey` | 必填 | 与设备共用的密钥，Base64 解码后必须为 32 字节 |
| `macAddress`、`localIp` | 可选 | 缺省时为空字符串 |
| `room`、`version` | 可选 | 分别默认为“默认房间”和 `1.0.0` |

正常配网由应用自动注册。设备 ID 和类型须以字母或数字开头，限 1 至 64 位字母、数字、下划线或连字符。密钥必须采用标准 Base64 编码，不接受全零密钥。网关先校验再提交设备和密钥，校验失败返回 400，保存失败返回 503 并回滚注册。注册成功返回 201。相同类型和密钥重新注册时沿用在线标记，换密钥后等待新上报。

删除会清除网关保存的设备密钥，开发板上的配网信息仍在。恢复接口只允许后续消息重新建立缓存，不会恢复密钥、原状态或房间设置。要恢复加密控制，请使用匹配的设备密钥重新注册，必要时按[重新配网步骤](setup.md#93-单台设备重新配网)操作。成功重新注册也会解除屏蔽。

### 命令失败与重试

网关默认等待应答 **5 秒**。客户端请求超时应给网络往返留出余量。未注册或已删除的 ID 返回 404，网关未连接 Broker 时返回 503。已登记但离线的设备仍可能超时，建议先查列表。

| 观察结果 | 解释 | 建议动作 |
| --- | --- | --- |
| HTTP 400，缺少 `action` | 请求未进入正常下发流程 | 修正请求体 |
| HTTP 504，`message` 为“设备响应超时” | 等待期内未匹配到应答，执行结果未知 | 重新查询状态，检查设备连接和应答 ID，再决定是否重发 |
| HTTP 504，`message` 为参数错误或“设备执行失败” | 已收到匹配的应答，但设备 `code` 不等于数字 200 | 核对类型、枚举和范围，修正后再提交 |

例如温湿度固件拒绝 1 秒的上报间隔，返回设备码 400。网关会把该拒绝转换为以下 HTTP 504 响应。客户端若只看 HTTP 状态码，容易误判为网络故障。

```json
{
  "code": 504,
  "message": "report_interval 最小为 2 秒",
  "timestamp": 1800000000000,
  "data": null
}
```

## 3. 设备动作与字段映射

以下是 `POST /devices/{deviceId}/action` 的 `params` 示例。字段名与大小写必须匹配。设备的属性与服务定义见 [TSL 目录](../software/SmartHome/entry/src/main/resources/rawfile/tsl/)。

| 设备类型 | `action` | HTTP `params` 示例 | 固件读取的参数 |
| --- | --- | --- | --- |
| `light` | `set_power` | `{"powerState":1}` | `power_state`，1 开、0 关 |
| `light` | `set_auto_mode` | `{"autoMode":1}` | `auto_mode`，1 启用、0 停用 |
| `door` | `set_door` | `{"status":true}` | 布尔值转为 `"open"` 或 `"close"` |
| `air_conditioner` | `set_ac` | `{"temperature":26,"fanSpeed":"mid"}` | `temperature`、`fan_speed`，支持按需提交 |
| `temp_humidity` | `set_temprh` | `{"reportInterval":30}` | `report_interval`，2 至 3600 的整数，单位为秒 |

空调模型还支持 `power`（0 或 1）、`mode`（`cool`、`heat`、`fan`、`dehumidify`、`auto`）和 `swing`（`auto`、`down`、`mid`、`up`）。温度范围为 16 至 30 ℃，风速可选 `auto`、`low`、`mid`、`high`。

| 类型 | MQTT `state` → HTTP / WebSocket `state` |
| --- | --- |
| 灯光 | `power_state → powerState`、`auto_mode → autoMode`、`pir_triggered → pirTriggered` |
| 门控 | `status` 的 `open/close` 转换为 `true/false`，`angle` 原名保留 |
| 空调 | `fan_speed → fanSpeed`，`power`、`mode`、`temperature`、`swing` 原名保留 |
| 温湿度 | `report_interval → reportInterval`，`temperature`、`humidity` 原名保留 |

**扩展注意事项**：网关按动作调用 `paramsCamelToSnake`，按设备类型调用 `stateSnakeToCamel`。上行只保留映射表中的字段。新增属性时即使两端使用同一个名字，也要补上行映射。下发时使用 App 字段名，直接传 `report_interval` 等映射目标键可能被过滤。

## 4. WebSocket 实时同步

连接 `/api/v1/ws` 后，网关主动发送初始快照，无需发送订阅命令。后续 JSON 消息统一使用 `eventType` 和 `data`。以下是第 1 节操作可能触发的推送。

```json
{
  "eventType": "DEVICE_STATE_CHANGED",
  "data": {
    "deviceId": "temp_humidity_a1b2",
    "state": { "temperature": 23.5, "humidity": 56, "reportInterval": 30 },
    "updateTime": 42000
  }
}
```

| `eventType` | `data` 字段 | 建议处理 |
| --- | --- | --- |
| `INITIAL_SYNC` | `devices[]` | 首次连接和重连后按设备 ID 校准本地列表，注意与 HTTP 的 `data.list` 区别 |
| `DEVICE_REGISTERED` | `deviceId`、`deviceType`、`room` | 新增或更新设备记录，等待在线信息 |
| `DEVICE_STATE_CHANGED` | `deviceId`、`state`、`updateTime` | 更新属性快照，避免将缺失字段重置为零 |
| `DEVICE_STATUS_CHANGED` | `deviceId`、`online`、`reason`、`updateTime` | 刷新在线标记，原因值为 `online` 或 `offline_lwt` |
| `DEVICE_REMOVED` | `deviceId` | 移除对应卡片与本地状态 |

网关每 30 秒发送 WebSocket 协议层 Ping 帧。另外，发送纯文本 `ping` 可收到纯文本 `pong`。请在解析 JSON 前区分文本心跳。当前事件没有序列号和断线重放接口，重连后以新快照为准。恢复接口不发送专门的恢复事件。

可在本机控制台页面的浏览器开发者工具中打开“网络 → WS”，刷新页面，再查看 `/api/v1/ws` 的消息。也可在[鸿蒙事件处理器](../software/SmartHome/common/src/main/ets/network/WSSEventHandler.ets)中核对事件分支。

## 5. MQTT 消息与应答

主题前缀为 `smarthome/device/{deviceId}/`。同一台设备在注册、主题、缓存和密钥索引中必须使用相同的 ID。

| 后缀 | 发布者 → 接收者 | 业务字段与用途 |
| --- | --- | --- |
| `cmd` | 网关 → 设备 | `msg_id`、`action`、`params`。网关以 QoS 1 发布，不保留命令 |
| `state` | 设备 → 网关 | 周期上报包含 `state` 和时间信息，命令应答还包含 `reply_to_msg_id`、`code`、`msg` |
| `status` | 设备或 Broker → 网关 | `status` 为 `online` 或 `offline`，异常断开可由 Broker 发布遗嘱消息 |

网关以 QoS 1 订阅 `smarthome/device/+/state` 和 `smarthome/device/+/status`。MQTT 的投递确认与设备业务应答是两个环节。只有匹配到等待中的 `reply_to_msg_id`，网关才能结束相应 HTTP 请求。固件扩展应考虑重复投递，优先使用“设置目标值”这类可重复执行的动作。

**报文封装**。网关下发的 `cmd` 使用 AES-256-GCM。加密前将业务 JSON 编码为 UTF-8，外层 JSON 包含十六进制字符串 `ciphertext`、`iv`（12 字节）与 `authTag`（16 字节）。这与注册密钥的 Base64 编码不同。`state`、`status` 以及离线遗嘱均使用同一加密信封。未注册、密钥不匹配或未封装的消息会被丢弃，不创建缓存记录。

**状态合并**。网关收到可处理的 `state` 后标记设备在线，按字段合并缓存，再匹配应答并广播状态。后续只上报温湿度时，已缓存的上报间隔仍可保留。失败应答或迟到应答也可能更新缓存并触发推送。收到 `status` 时，只有 `status === "online"` 才设置在线标记。

## 6. 蓝牙配网与注册

配网涉及 BLE 和 HTTP 两条连接。手机通过 BLE 将设备接入网络，再通过 HTTP 注册设备。下表以 [BLE 常量](../software/SmartHome/common/src/main/ets/ble/BLECharacteristics.ets)和[配网实现](../software/SmartHome/common/src/main/ets/ble/BLEProvisioner.ets)为准。

| GATT 对象 | UUID | 用途 |
| --- | --- | --- |
| 配网服务 | `0000FF01-0000-1000-8000-00805F9B34FB` | 在待配网设备上发现服务 |
| 写入特征 | `0000FF02-0000-1000-8000-00805F9B34FB` | 手机写入配网 JSON |
| 通知特征 | `0000FF03-0000-1000-8000-00805F9B34FB` | 手机接收设备处理结果 |

1. 扫描 `SmartHome_{类型代号}_{四位后缀}`。当前代号 `Light`、`Door`、`AC`、`TH` 分别对应灯、门控、空调和温湿度。例：`SmartHome_TH_A1B2` 对应 `temp_humidity_a1b2`。
2. 连接 GATT 并订阅通知，再写入 `ssid`、`pwd`、`token`、`aes_key`、`gateway_ip`、`device_id`。`token` 是兼容字段，固件不依靠它鉴权。其中 `gateway_ip` 只填网关 IP，固件另行使用固定端口 8883。
3. BLE 写入后，应用使用相同的设备 ID 和密钥向网关提交 `deviceId` 和 `aesKey` 等注册字段，以 HTTP 201 确认注册成功。应用在后台处理 200 或 202 通知，注册过程不等待通知结果。例如温湿度固件的 202 仅表示已收到参数，设备仍在连接 Wi-Fi。
4. 核对设备是否实际连接 Broker、列表中是否在线以及是否有新状态。BLE 写入成功、网关注册成功和设备在线需分别检查。

## 7. 联调与故障定位

| 现象 | 最先核对的证据 | 下一步 |
| --- | --- | --- |
| 配网后能看到设备，但没有状态 | 注册是否返回 201，设备串口是否连上 8883 | 确认网关与设备保存了同一份密钥，核对主题中的 ID |
| 下发后总是超时 | 网关是否发布 `cmd`，固件是否在 `state` 应答 | 比较 `msg_id` 和 `reply_to_msg_id`，核对应答到达时间 |
| 收到 504 但设备快速回报 | 查看 HTTP `message` 和设备应答 `code` | 先处理参数错误，避免重复发送相同请求 |
| MQTT 有新属性，App 看不到 | 对比 MQTT 业务字段、HTTP 列表与 WS 推送 | HTTP 也缺失时检查上行映射，仅 UI 缺失时检查 TSL 和属性 ID |
| 恢复后仍无法控制 | 查看是否重新注册并同步密钥 | 按第 2 节恢复注册，保留其他设备数据 |

建议在独立测试设备上覆盖一次正常控制、一次越界输入和一次 WebSocket 重连。没有硬件时可先验证健康检查、列表结构和初始同步。部署与日志命令见[故障定位](setup.md#8-故障定位)。

## 可选云服务

默认 Compose 只启动局域网组件。要自行接入 IoTDA，需要为 bridge-server 设置 `IOTDA_ENABLED=true`、`IOTDA_ENDPOINT`、`IOTDA_GW_DEVICE_ID`、`IOTDA_GW_SECRET` 和 `IOTDA_CA_CERT`。四类产品 ID 对应环境变量 `IOTDA_PRODUCT_LIGHT`、`IOTDA_PRODUCT_DOOR`、`IOTDA_PRODUCT_AIR_CONDITIONER` 和 `IOTDA_PRODUCT_TEMP_HUMIDITY`。通过运行环境注入配置，请勿将凭据写入源码。

[云端中继](../gateway/v1_virtual/cloud-backend/server.js)会返回 IAM 令牌。中继强制验证服务端 Bearer 令牌，需由完成用户鉴权的代理注入。具体要求见[中继配置](../SECURITY.md#可选令牌中继)。不要将该接口直接暴露到公网。[App 云服务](../software/SmartHome/common/src/main/ets/network/CloudApiService.ets)中的中继地址与网关 ID 是占位值，配置自己的受保护服务后再启用云端访问。
