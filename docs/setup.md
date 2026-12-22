# SmartHome 局域网部署指南

本指南用于在独立测试网络中部署 HarmonyOS 应用、Node.js 网关、Mosquitto 和 ESP32。完成后，手机可通过 BLE 为设备配网，并通过局域网查看状态、下发控制指令。无需云账号、域名或内网穿透。首次构建仍需下载镜像、软件包和开发工具依赖。

[部署前检查](#1-部署前检查) · [生成证书](#2-生成并验证证书) · [启动网关](#3-配置并启动网关) · [验证服务](#4-验证网关服务) · [安装应用](#5-安装并配置鸿蒙应用) · [烧录与配网](#6-烧录与蓝牙配网) · [验收](#7-端到端验收) · [排障](#8-故障定位) · [维护](#9-维护与恢复)

> **适用范围**　当前配置允许匿名 MQTT 连接，控制接口没有用户鉴权。请使用隔离的开发网络和低压演示设备。禁止把这些端口映射到公网。不要用此配置控制真实门锁、市电负载或其他安全关键设备。

## 1. 部署前检查

### 1.1 选择部署方式

| 目标 | 证书命令 | 监听地址 | 后续步骤 |
| --- | --- | --- | --- |
| 仅在电脑预览控制台 | `python tools/setup_tls.py` | 不设置 `BIND_IP`，保留默认回环地址 | 按[首页快速启动](../README.md#在本机运行)操作即可 |
| 手机与 ESP32 联调 | `python tools/setup_tls.py 192.168.1.100` | 在网关的 `.env` 指定实际局域网 IPv4 | 从本节开始依次完成第 1 至 7 节 |

**以下命令均在解压后的项目根目录执行**，该目录应能直接看到 `README.md`、`gateway`、`hardware`、`software` 和 `tools`。命令中的 `192.168.1.100` 代表运行 Docker 的电脑，请全文替换为本机实际地址。若之前已按本机模式生成证书，先阅读[证书及地址变更](#92-证书及地址变更)。

### 1.2 准备环境

| 位置 | 需要准备 | 检查标准 |
| --- | --- | --- |
| 网关电脑 | Docker 引擎、Docker Compose v2 或更新版本、Python 3.9+、OpenSSL 1.1.1+、curl | Docker 能运行 Linux 容器，命令可从终端调用 |
| 应用开发机 | DevEco Studio、HarmonyOS SDK 6.0.0（API 20）、本地签名配置 | 能打开并同步 `software/SmartHome` |
| 手机 | HarmonyOS 5.0.1（API 13）或更高版本、BLE、Wi-Fi | 能安装本地签名应用并授权蓝牙 |
| 固件开发机 | Arduino IDE、匹配板型的 ESP32 支持包、USB 数据线 | 能选中正确的开发板与串口 |
| 设备 | 支持 Wi-Fi 与 BLE 的 ESP32 和对应外设 | 先准备一套，单设备验收后再批量接入 |

开发工具可安装在同一台电脑。网关通过 Docker 构建，宿主机无需单独安装 Node.js 或 Mosquitto。

```sh
docker version
docker compose version
python --version
openssl version
curl --version
```

`docker version` 应同时输出 Client 和 Server 信息。如果只有客户端信息，先启动 Docker Desktop 或 Docker 服务。Linux/macOS 如果使用 `python3`，将后续命令中的 `python` 一并替换。Windows PowerShell 中的 curl 示例请使用 `curl.exe`。

### 1.3 确认网络与端口

1. 在 Windows 执行 `ipconfig`，Linux 执行 `ip -4 addr`，macOS 可在网络设置中查看当前网卡。选择手机和开发板能访问的物理网卡 IPv4。排除路由器默认网关、Docker 虚拟网卡、VPN 地址和 `127.0.0.1`。
2. 建议在路由器为网关电脑保留 DHCP 地址。手机和 ESP32 加入同一个测试局域网，确保设备间能互访。常见 ESP32 开发板请准备 2.4 GHz Wi-Fi。访客网络的客户端隔离可能阻断访问。
3. 确认主机和手机日期、时间正确。核对端口占用，Windows 可运行 `Get-NetTCPConnection -State Listen -LocalPort 3000,3443,8883 -ErrorAction SilentlyContinue`，Linux 可运行 `ss -lnt`。首次启动前如已有监听，请先查明进程来源。
4. 在防火墙中仅允许所需测试设备访问 TCP 3443 和 8883。保持其他网络访问受限。无需开放 UDP 广播端口，本文使用手动配置。

| 发起端 | 目标 | 用途 |
| --- | --- | --- |
| 网关电脑浏览器 | `http://127.0.0.1:3000` | 本机 Web 控制台、HTTP 与 WS 调试 |
| HarmonyOS 手机 | `https://192.168.1.100:3443` | 健康检查、注册、设备列表和控制 |
| HarmonyOS 手机 | `wss://192.168.1.100:3443/api/v1/ws` | 实时状态推送，由应用建立 |
| ESP32 | `192.168.1.100:8883` | MQTTS，固件固定使用 8883 |
| 网关容器 | `mqtts://mosquitto:8883` | Docker 内部服务名，仅容器使用 |

## 2. 生成并验证证书

### 2.1 首次签发

在一份工作副本中只执行一次。脚本生成临时开发 CA、有效期 180 天的服务端证书和三端所需的信任文件。CA 私钥随临时目录清理。若任一目标文件已存在，脚本会停止以免覆盖原配置。

```sh
python tools/setup_tls.py 192.168.1.100
```

看到 `server.crt: OK` 后检查以下文件。**不要分别在三台电脑上运行脚本**，每次生成的 CA 都不同。

| 生成文件 | 使用方 | 处理要求 |
| --- | --- | --- |
| `gateway/v1_virtual/certs/ca.crt` | 网关、Mosquitto、诊断工具 | 用于验证服务端证书 |
| `gateway/v1_virtual/certs/server.crt` | 网关与 Mosquitto | 包含网关 IP 和容器服务名 |
| `gateway/v1_virtual/certs/server.key` | 网关与 Mosquitto | 私钥只保留在网关，限制读取权限 |
| `hardware/common/certs.h` | 四套 ESP32 固件 | 编译前放到固件工程的对应路径 |
| `software/SmartHome/entry/src/main/resources/rawfile/certs/ca.crt` | HarmonyOS 应用 | 构建前放入应用资源目录 |

分机开发时，只向相应开发机传送表中最后两项各自所需的文件。不要复制整个网关目录。生成的文件不随源码发布。

### 2.2 验证证书身份

```sh
openssl x509 -in gateway/v1_virtual/certs/server.crt -noout -dates -ext subjectAltName
openssl verify -CAfile gateway/v1_virtual/certs/ca.crt -verify_ip 192.168.1.100 gateway/v1_virtual/certs/server.crt
openssl verify -CAfile gateway/v1_virtual/certs/ca.crt -verify_hostname mosquitto gateway/v1_virtual/certs/server.crt
```

第一条命令应列出实际局域网 IP 和 `DNS:mosquitto`，后两条均应返回 `OK`。IP 校验失败时先更正证书，单独修改监听地址无法解决证书身份不匹配。

Linux 上脚本可能将私钥设为仅所有者可读。如果 Mosquitto 日志明确提示读取私钥时 `Permission denied`，且使用默认镜像和常规 UID 映射，可执行以下命令授予容器用户读取权，再重启服务。自定义镜像或 rootless Docker 需先核对实际 UID 映射。不要将私钥设为所有人可读。

```sh
sudo setfacl -m u:1883:r gateway/v1_virtual/certs/server.key
```

## 3. 配置并启动网关

### 3.1 设置监听地址

在 [gateway/v1_virtual](../gateway/v1_virtual/) 目录创建纯文本文件 `.env`。已有文件只修改对应行，避免覆盖其他配置。Windows 请确认文件名没有附加 `.txt`。

```dotenv
BIND_IP=192.168.1.100
```

只填 IP，不加协议、端口或路径。后续命令显式传入 `--env-file`。如果终端已有同名环境变量，它可能覆盖文件值，请以渲染结果为准。

```sh
docker compose --env-file gateway/v1_virtual/.env -f gateway/v1_virtual/docker-compose.yml config
```

核对展开后的 `ports`。端口 3000 的 `host_ip` 应为 `127.0.0.1`，3443 与 8883 的 `host_ip` 应为网关局域网地址。服务只有 `bridge-server` 和 `mosquitto`，`IOTDA_ENABLED` 保持关闭。

### 3.2 构建并观察启动过程

```sh
docker compose --env-file gateway/v1_virtual/.env -f gateway/v1_virtual/docker-compose.yml up -d --build
docker compose --env-file gateway/v1_virtual/.env -f gateway/v1_virtual/docker-compose.yml ps -a
docker compose --env-file gateway/v1_virtual/.env -f gateway/v1_virtual/docker-compose.yml logs --tail 80 mosquitto bridge-server
```

两项服务应持续处于运行状态。网关先于 Broker 就绪时可能短暂重连。等待日志出现 `已安全连接 Broker` 和 `已订阅`，并确认订阅了 `smarthome/device/+/state` 与 `smarthome/device/+/status`。缺少 HTTPS 证书、私钥或 Broker CA 时服务将拒绝正常启动，请先修复证书挂载。

## 4. 验证网关服务

按顺序执行，前一层通过后再继续。这样即使没有开发板，也能先验证网关。

### 4.1 本机 HTTP 和页面

```sh
curl --fail --show-error --connect-timeout 5 http://127.0.0.1:3000/api/v1/health
curl --fail --show-error --connect-timeout 5 http://127.0.0.1:3000/api/v1/devices
```

健康检查应返回 `code: 200`、`message: "ok"` 和时间戳。设备列表位于 `data.list`，数量位于 `data.total`。浏览器打开 [本机控制台](http://127.0.0.1:3000/) 应能加载页面。

> 缓存为空时，网关会显示离线示例 `door_01`。健康接口成功只说明 HTTP 进程可响应，示例设备也不能用于验证真实硬件。

### 4.2 局域网 HTTPS 与 MQTTS

在网关电脑执行以下命令。若要从另一台测试电脑验证网络可达性，只需复制 CA 公钥证书并相应调整 `--cacert` 或 `-CAfile` 路径。

```sh
curl --fail --show-error --connect-timeout 5 --cacert gateway/v1_virtual/certs/ca.crt https://192.168.1.100:3443/api/v1/health
openssl s_client -connect 192.168.1.100:8883 -CAfile gateway/v1_virtual/certs/ca.crt -verify_ip 192.168.1.100 -verify_return_error -brief
```

HTTPS 应返回与本机相同的健康结果。第二条命令应完成 TLS 握手并显示 `Verification: OK`，看到结果后可按 Ctrl+C 退出。该命令只测试 TLS，MQTT 订阅仍需结合第 3 节的网关日志判断。

手机浏览器可能不信任开发 CA。请用包含对应 CA 的应用复核，不要关闭证书校验，也无需把开发 CA 安装到手机系统信任库。

## 5. 安装并配置鸿蒙应用

1. **打开工程**。用 DevEco Studio 打开 [software/SmartHome](../software/SmartHome/) 整个目录。确认能看到 `entry` 和 `common` 两个模块，完成依赖同步，按 [build-profile.json5](../software/SmartHome/build-profile.json5) 配置目标 SDK。
2. **核对资源**。确认第 2 节生成的应用 CA 位于 `entry/src/main/resources/rawfile/certs/ca.crt`。若替换过 CA，请重新构建并安装应用。
3. **部署到真机**。在本机配置调试签名，连接支持 BLE 的手机，确认设备授权后运行 `entry`。签名证书、密码和 IDE 回写的本机签名路径不得提交到仓库。
4. **手动配置网关**。在首页选择“手动配置”。已有配置时，在“网关配置”页选择“重新配置”。逐项填写下表，然后点击“配置网关”。
5. **核对结果**。应用会请求 `/api/v1/health` 并保存网关配置。回到首页，确认能刷新设备列表。若停留在连接页面，先检查第 4.2 节和手机所在网络。

| 页面字段 | 示例值 | 易错点 |
| --- | --- | --- |
| 网关 IP | `192.168.1.100` | 只填网关电脑的地址，勿填路由器或手机 IP |
| 网关端口 | `3443` | 手动改掉默认的 `3000` |
| 协议 | `HTTPS` | 鸿蒙应用仅允许 HTTPS 和 WSS |

手机使用 Wi-Fi 访问网关，蓝牙用于设备首次配网。Docker 默认配置未发布自动发现所需的广播端口，未发现网关时可直接使用手动配置。

## 6. 烧录与蓝牙配网

### 6.1 选择固件并检查接线

在 Arduino IDE 中安装对应 ESP32 板卡支持包和公共库 `PubSubClient`、`ArduinoJson`，再安装表中的附加依赖。下表按当前草图列出信号引脚。接线前断电，核对开发板型号、外设接口与供电要求。不同板型的可用引脚可能不同。

| 设备与草图 | 默认信号连接 | 附加依赖 | BLE 广播名前缀 |
| --- | --- | --- | --- |
| [温湿度](../hardware/temp-humidity/temp_humidity_controller/temp_humidity_controller.ino) | SHT3X 的 SDA 接 GPIO21，SCL 接 GPIO22，默认地址 `0x44` | Adafruit SHT31 及其依赖 | `SmartHome_TH_` |
| [灯光](../hardware/light/light_controller/light_controller.ino) | 继电器 IN 接 GPIO12，低电平触发，感应输入接 GPIO14 | 无 | `SmartHome_Light_` |
| [门控](../hardware/door/door_controller/door_controller.ino) | SG90 舵机信号接 GPIO13 | ESP32Servo | `SmartHome_Door_` |
| [空调模型](../hardware/airconditioning/airconditioning_controller/airconditioning_controller.ino) | OLED 的 SDA 接 GPIO21，SCL 接 GPIO22，复位定义为 GPIO27 | 保留草图同目录的 `oledfont.h` | `SmartHome_AC_` |

### 6.2 编译与首次启动

1. 每块板选择一个草图，保留原目录层级。确认 `hardware/common/certs.h` 与网关来自同一次签发。
2. 选择实际板型和 USB 串口，先编译，再上传。如果构建工具无法解析 `../../common/certs.h`，可把生成的头文件复制到草图目录，将引用改为 `#include "certs.h"`。以后换证时也要同步更新该副本。
3. 打开串口监视器，设为 **115200 波特率**。观察外设初始化及配网提示。默认串口不再输出设备标识或网络参数。已配网设备可能直接读取 NVS 中的历史配置并连接，不一定重新广播。
4. 未配网设备广播名由表中前缀和四位后缀组成。建议每次只给一台新设备上电，在手机中核对广播名前缀和后缀。等待配网超过约 5 分钟时，固件会重启，手机端可能需要重新扫描。

### 6.3 在应用内完成配网

1. 打开手机 Wi-Fi 和蓝牙，确认网关已配置。在首页设备列表点击右上角“＋”，按提示授予蓝牙权限。
2. 选中对应的 `SmartHome_…` 设备。检查 Wi-Fi 名称，填写测试网络密码，点击“开始配网”。设备需要能访问网关的 8883 端口。
3. 保持手机靠近设备并留在页面。应用通过 BLE 下发网络参数、网关 IP、设备 ID 和生成的设备密钥，然后向网关的 `/api/v1/devices/register` 注册。
4. 显示完成后返回列表，对照串口确认 Wi-Fi 和 MQTTS 已连接，再检查真实设备是否在线。若蓝牙写入成功但注册失败，先修复手机到网关的连接，再重试。设备不再广播时按第 9.3 节处理。

## 7. 端到端验收

先验收一台设备，再逐台接入其他设备。建议同时打开手机详情页、本机控制台和串口监视器。

| 检查项 | 操作 | 通过标准 |
| --- | --- | --- |
| 服务可用 | 执行第 4 节检查 | 两个健康检查均成功，MQTTS 证书验证通过，网关已订阅 |
| 设备注册 | 重新读取 `/api/v1/devices` | 实际设备 ID、类型与板卡一致，`online` 为 `true` |
| 控制回路 | 按下表执行一次操作 | 设备实际动作或参数发生变化，随后页面显示设备回报的值 |
| 实时推送 | 在另一端改变状态，保持手机详情页打开 | 手机无需手动刷新即可收到新状态 |
| 重连恢复 | 对测试板断电再上电，等待网络重连 | 观察离线与恢复过程，原设备 ID 重新在线，无重复记录 |
| 网关持久化 | 重启网关服务，再刷新列表并发送一次控制 | 设备仍可识别，指令可执行，状态可更新 |

| 设备 | 建议验收动作 | 观察点 |
| --- | --- | --- |
| 温湿度 | 将上报间隔设为 30 秒，观察至少两个周期 | `reportInterval` 回显为 30，温湿度持续更新 |
| 智能灯 | 先关闭自动模式，再手动开关低压演示灯 | 实际灯态与 `powerState` 同步 |
| 门控模型 | 在舵机活动范围无阻挡时执行开、关 | 舵机动作与 `status` 回报一致 |
| 空调模型 | 开启模型并调整设定温度 | OLED 显示和 App 设定值一致 |

若控制后只有界面立即变化，请检查稍后的设备上报。可对照[接口与消息流](protocol.md)追踪 `cmd`、`state` 和 `status`，确认指令到达并收到对应应答。

## 8. 故障定位

先确定最后一个通过的检查点。如需观察一次完整请求，在网关另开终端执行下列命令，然后复现问题。按 Ctrl+C 仅退出日志跟踪。

```sh
docker compose --env-file gateway/v1_virtual/.env -f gateway/v1_virtual/docker-compose.yml logs -f --tail 50 bridge-server mosquitto
```

| 现象 | 优先检查 | 处理方法 |
| --- | --- | --- |
| Docker 无法连接引擎 | `docker version` 是否有 Server | 启动引擎并切换到 Linux 容器，重试第 3 节 |
| 启动报端口占用或无法绑定地址 | 本机网卡地址、端口占用、Compose 展开结果 | 核对 DHCP 地址和 `BIND_IP`，确认没有另一套网关占用同一端口 |
| Mosquitto 退出或网关持续重连 | Broker 日志、私钥权限、证书文件名 | 检查 `certs` 挂载和第 2.2 节的主机名验证，按需修复权限 |
| 本机 3000 正常，手机连接超时 | 从另一台局域网电脑测试 3443 | 检查手机协议和端口、监听地址、防火墙、访客网络及 VPN 路由 |
| HTTPS 提示证书错误 | SAN、有效期及应用内 CA | 重做第 2.2 节，确认应用打包了同一份 CA，再重新安装 |
| 扫描不到开发板 | 串口是否显示 BLE 广播 | 核对权限、手机蓝牙和五分钟超时，已配网设备先查其联网状态 |
| 配网卡在 Wi-Fi 连接 | 串口、SSID、频段、密码 | 核对设备支持的 Wi-Fi 频段，确认测试网络无需网页认证 |
| 手机显示配网完成但设备离线 | 设备串口和 Broker 日志 | 检查设备保存的网关地址、8883 可达性、固件 CA 及网关注册结果 |
| 设备在线但指令超时 | 网关是否发出 `cmd`，设备是否回报 `state` | 核对设备 ID、密钥是否匹配以及 `reply_to_msg_id`，必要时重新配网 |
| 手动刷新有效但页面不自动更新 | 应用的 WebSocket 连接 | 核对 WSS 使用 3443 和 `/api/v1/ws`，排除代理或网络切换导致的断连 |
| SHT3X 无读数 | 串口传感器初始化提示 | 检查 SDA、SCL 及模块地址。使用 `0x45` 时同步修改 `SHT3X_I2C_ADDR` 并重刷 |

日志和截图可能包含设备标识、网络地址、Wi-Fi 名称或消息内容。提交问题时只保留相关时间段、错误码和脱敏后的错误信息。

## 9. 维护与恢复

### 9.1 停启与备份

以下命令按需单独执行。日常停机用 `stop`，恢复已停止的容器用 `start`。更新源码或修改 `.env` 后重新执行 `up -d --build`，仅执行 `restart` 不会应用新的端口绑定。

```sh
docker compose --env-file gateway/v1_virtual/.env -f gateway/v1_virtual/docker-compose.yml stop
docker compose --env-file gateway/v1_virtual/.env -f gateway/v1_virtual/docker-compose.yml start
docker compose --env-file gateway/v1_virtual/.env -f gateway/v1_virtual/docker-compose.yml restart bridge-server
docker compose --env-file gateway/v1_virtual/.env -f gateway/v1_virtual/docker-compose.yml up -d --build
```

如需移除容器和默认网络，可执行下列命令。保留命名卷，之后通过 `up -d --build` 恢复服务。

```sh
docker compose --env-file gateway/v1_virtual/.env -f gateway/v1_virtual/docker-compose.yml down
```

变更前先停止服务，按下表备份到仓库外受访问控制的位置。记录部署版本和证书有效期，以便恢复时匹配。

| 数据位置 | 内容 | 恢复注意事项 |
| --- | --- | --- |
| `gateway/v1_virtual/bridge-server/data/` | `registry.json` 统一保存设备密钥、缓存和删除记录，旧版迁移见[升级说明](../SECURITY.md#从旧版本升级) | 整目录加密备份，确保设备密钥与现有固件配网记录匹配 |
| Compose 命名卷 `mqtt-data` | Mosquitto 持久化数据 | 通过 Docker 卷管理工具单独备份；不要使用 `down -v` 清理日常环境 |
| 网关 `.env`、`certs/` 及两端生成文件 | 监听地址、证书、私钥和信任根 | 成套保存，恢复时核查权限、IP 和有效期 |

恢复时保持服务停止，先还原配置与数据，再启动服务并重新完成第 4 和第 7 节。切勿将备份、容器卷或运行目录打入公开发布包。

### 9.2 证书及地址变更

定期检查证书有效期。以下命令检查未来 30 天内是否过期，退出码为 0 表示在该时间窗内仍有效。非零时检查到期时间和文件读取错误。

```sh
openssl x509 -in gateway/v1_virtual/certs/server.crt -noout -checkend 2592000
```

从本机预览切换到局域网、网关 IP 改变或证书需要续期时，按以下顺序操作。

1. 停止服务并做第 9.1 节备份。将第 2.1 节列出的五个生成文件移到仓库外，保留原始数据目录与卷。
2. 用新的网关 IPv4 重新运行签发脚本，更新 `.env`，完成第 2 至 4 节。每次重新签发均生成新的 CA。
3. 同步新的应用 CA 与固件头文件，重新安装应用并烧录所有测试板。若曾将 `certs.h` 复制到草图目录，更新每份副本。
4. 在手机上核对网关地址。若网关 IP 或 Wi-Fi 参数改变，按下一节重新配网。仅换证时先检查原配网记录能否继续使用。
5. 重新完成验收。若需回退，恢复仍有效的原证书、对应应用和固件，并确认原 IP 仍可使用。

### 9.3 单台设备重新配网

优先排除网关故障。以下步骤会清除目标开发板中的配网记录，不会自动清除网关缓存。

1. 确认目标板卡和设备 ID，打开 115200 波特率串口监视器。
2. 让开发板正常启动，**在启动后的 5 秒窗口内尽早按住 BOOT 至少 3 秒**，看到清除提示后松开。不要按住 BOOT 再上电，以免进入下载模式。
3. 等待重启和新的 BLE 广播。在应用内重新扫描、配网并核对网关注册结果。
4. 验证实际设备上报与控制，确认没有重复记录。无需清空整个网关的数据。

---

[返回项目首页](../README.md) · [接口与消息流](protocol.md) · [证书生成脚本](../tools/setup_tls.py) · [Compose 配置](../gateway/v1_virtual/docker-compose.yml)
