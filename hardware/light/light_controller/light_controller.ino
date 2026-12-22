/**
 * 智能灯控制器 - ESP32 固件 (继电器输出端驱动 LED 模拟家用灯, BLE 配网, 安全传输版)
 * ============================================
 * 硬件平台:   ESP32 Dev Module
 * 控制方式:   GPIO 驱动继电器 → 继电器输出端 (COM/NO) 串入 LED 灯珠模拟家用灯
 *             GPIO 读取 PIR 传感器 → 实现"人来灯亮、人走灯灭"自动感应

 * 安全通信:   MQTTS (TLS 1.2, 端口 8883) + AES-256-GCM 数据加密
 * 设备 ID:    由 APP 通过 BLE 配网下发，格式 light_{MAC后四位}（如 light_0A2B）
 * 功能:       继电器通断控制 LED 亮/灭, PIR 自动模式, MQTT 状态反馈, LWT 在线监控
 * 认证方式:   烧录 CA 根证书实现单向 TLS 认证 (验证 Broker 身份)
 * ============================================
 *
 * PIR 传感器说明（⚠️ 重要）:
 *   协议文档中定义的 PIR 红外检测模块 当前使用「红外避障模块」暂代。
 *   红外避障模块检测逻辑: 有障碍物 → LOW, 无障碍物 → HIGH
 *   后续改回 PIR 模块时需修改:
 *     (1) PIR_TRIGGERED 宏: LOW → HIGH
 *     (2) 硬件接线: 红外避障模块 → PIR 红外人体检测模块
 *

 *   1. 开机检测 NVS 中是否已保存配网信息
 *   2. 未配网 → 启动 BLE 广播 "SmartHome_Light_XXXX"，等待 APP 下发凭证
 *   3. APP 通过特征值 0xFF02 写入 {ssid,pwd,token,aes_key,gateway_ip}
 *   4. ESP32 连接 WiFi → 存储凭证到 NVS → 通过 0xFF03 通知 APP 结果
 *   5. 已配网 → 直接从 NVS 加载凭证，跳过 BLE，连接 WiFi + MQTTS
 *
 * 依赖库 (Arduino Library Manager):
 *   - PubSubClient    by Nick O'Leary    (MQTT 客户端)
 *   - ArduinoJson     by Benoit Blanchon (JSON 解析与构建, v6.x)
 *   - ESP32 BLE Arduino   (ESP32 核心自带)
 *   - Preferences         (ESP32 核心自带, NVS 存储)
 *
 * 硬件接线:
 *   控制侧 (ESP32 → 继电器模块):
 *     ESP32 GPIO 12  →  继电器 IN   (低电平触发)
 *     ESP32 GND       →  继电器 GND
 *     ESP32 5V/VIN    →  继电器 VCC
 *
 *   输出侧 (继电器输出端 → LED 模拟家用灯):
 *     ESP32 5V/VIN  →  LED 阳极(+)  →  [220Ω电阻]  →  继电器 NO
 *     继电器 COM      →  GND
 *
 *   传感器侧 (ESP32 → 红外避障模块 [暂代 PIR]):
 *     ESP32 GPIO 14  →  红外避障模块 OUT (信号)
 *     ESP32 5V/VIN   →  红外避障模块 VCC
 *     ESP32 GND      →  红外避障模块 GND
 *
 *   ── 工作原理 ──
 *   GPIO 12 输出 LOW  →  继电器吸合 (COM-NO 导通)
 *     → 5V → LED → 电阻 → NO → COM → GND 回路闭合  →  LED 点亮 (模拟开灯)
 *   GPIO 12 输出 HIGH →  继电器断开 (COM-NO 断开)
 *     → 回路断开  →  LED 熄灭 (模拟关灯)
 *
 * 烧录前修改:
 *   - 首次烧录无需修改任何配置，WiFi/密钥/gateway_ip 均通过 BLE 配网动态下发
 *   - DEVICE_ID 由 APP 通过 BLE 配网下发，格式为 light_{MAC后四位}
 *   - CA 根证书在 common/certs.h 中统一维护
 */

// ── 固件体积优化 ──
#define MQTT_MAX_PACKET_SIZE 768               // AES-GCM 加密载荷足够
#define ARDUINOJSON_ENABLE_STD_STRING 0         // 禁用 std::string 支持，减少 Flash
#define ARDUINOJSON_ENABLE_ARDUINO_STRING 1     // 仅保留 Arduino String

#include <WiFi.h>
#include <WiFiClientSecure.h>
#include <PubSubClient.h>
#include <ArduinoJson.h>
#include <mbedtls/gcm.h>
#include <mbedtls/base64.h>
#include <BLEDevice.h>
#include <BLEServer.h>
#include <BLEUtils.h>
#include <BLE2902.h>
#include <Preferences.h>

// ==================== BLE 配网 UUID 定义 ====================

#define BLE_SERVICE_UUID        "0000FF01-0000-1000-8000-00805F9B34FB"
#define BLE_CHAR_WRITE_UUID     "0000FF02-0000-1000-8000-00805F9B34FB"
#define BLE_CHAR_NOTIFY_UUID    "0000FF03-0000-1000-8000-00805F9B34FB"

// ==================== NVS 存储键 ====================

#define NVS_NS           "smarthome"
#define NVS_KEY_SSID     "wifi_ssid"
#define NVS_KEY_PWD      "wifi_pwd"
#define NVS_KEY_AES      "aes_key_b64"
#define NVS_KEY_GW       "gateway_ip"
#define NVS_KEY_DEV_ID   "device_id"

// ==================== 用户配置区（首次烧录无需修改，配网后自动保存至 NVS） ====================

// BOOT 按键引脚 (GPIO0)，长按清除配网记录
#define BOOT_BUTTON_PIN  0
#define BOOT_LONG_PRESS_MS  3000
/** 默认设备 ID：仅作为 APP 未下发 device_id 时的回退值 */
const char* DEFAULT_DEVICE_ID = "light_fallback";

// MQTT Broker 端口（固定值，生产环境使用 MQTTS 8883）
const uint16_t MQTT_PORT = 8883;  // MQTTS (TLS 1.2) 安全端口

// 引脚配置
const int RELAY_PIN = 12;                             // 继电器控制引脚 (GPIO 12)
// LED 接在继电器输出端 (COM/NO), 不由 GPIO 直接控制, 无需额外引脚

// ---- PIR 红外检测模块引脚（⚠️ 当前使用红外避障模块暂代） ----
const int PIR_PIN       = 14;   // PIR/红外避障模块 信号输入引脚 (GPIO 14)
// 红外避障模块: 有障碍物 → LOW = 触发, 无障碍物 → HIGH = 未触发
// TODO: 改回 PIR 模块后需修改为 HIGH (PIR 有人时输出 HIGH)
const int PIR_TRIGGERED = LOW;  // 红外避障触发电平 (改回 PIR 后: HIGH)

// 继电器触发逻辑 (低电平触发)
const int RELAY_ON  = LOW;                            // 继电器吸合 = 开灯
const int RELAY_OFF = HIGH;                           // 继电器断开 = 关灯

// ---- 安全配置（CA 证书，由共享头文件提供） ----
// AES 密钥将通过 BLE 配网动态下发并存储于 NVS，不再硬编码
#include "../../common/certs.h"

// ==================== 运行时配置（从 NVS 加载或 BLE 配网下发） ====================

String wifiSSID      = "";    // WiFi SSID
String wifiPassword  = "";    // WiFi 密码
String aesKeyBase64  = "";    // Base64 编码的 AES-256 密钥（由 APP HUKS 生成）
String gatewayIP     = "";    // 网关局域网 IP
String deviceId      = DEFAULT_DEVICE_ID;

// AES 密钥缓冲区（32 字节，从 Base64 解码而来）
uint8_t aesKeyDynamic[32];
bool    aesKeyFromProvisioning = false;  // true = 密钥来自 BLE 配网下发

// 配网状态
bool    provisioned = false;   // 是否已完成配网

// 异步配网状态机（避免在 BLE 回调中阻塞等待 WiFi）
bool    pendingWiFiConnect = false;  // 是否有待处理的 WiFi 连接
String  pendingSSID = "";
String  pendingPWD  = "";
String  pendingAES  = "";
String  pendingGW   = "";

// ==================== BLE 全局对象 ====================

BLEServer*         pBLEServer         = nullptr;
BLECharacteristic* pCharWrite         = nullptr;  // 0xFF02 Write
BLECharacteristic* pCharNotify        = nullptr;  // 0xFF03 Notify
bool               bleDeviceConnected = false;
bool               bleProvisionDone   = false;
String             bleStatusMessage   = "";       // 配网结果消息

// ==================== MQTT Topic ====================

String topic_cmd;       // smarthome/device/{deviceId}/cmd
String topic_state;     // smarthome/device/{deviceId}/state
String topic_status;    // smarthome/device/{deviceId}/status

// ==================== 全局对象 ====================

WiFiClientSecure wifiClient;
PubSubClient  mqttClient(wifiClient);

// 灯当前状态
int  manualPower  = 0;        // 0=手动关灯, 1=手动开灯（优先级最高）
int  autoMode     = 0;        // 0=自动模式关闭, 1=自动模式开启
int  pirTriggered = 0;        // 0=未检测到人, 1=检测到人（当前由红外避障模块读取）
bool deviceOnline  = false;

// ==================== 函数声明 ====================

// NVS 存储
bool loadFromNVS();
void saveToNVS(const String& ssid, const String& pwd, const String& aesB64, const String& gwIP);
void decodeAesKeyFromBase64(const String& b64);

// BLE 配网
void startBLEProvisioning();
String getBLEDeviceName();

// WiFi / MQTT
void connectWiFiProvisioned();
void connectMQTT();
void mqttCallback(char* topic, byte* payload, unsigned int length);
void handleCommand(const String& msgId, const String& action, JsonObject params);
void setManualPower(int power);
void setAutoMode(int mode);
void applyLightState();
void publishState(const String& replyToMsgId, int code, const String& msg);
void publishStatus(const String& status);
unsigned long long getTimestamp();

// AES-GCM
String aesEncrypt(const String& plaintext);
String aesDecrypt(const char* jsonStr);
static uint8_t hexCharToByte(char c);
static void hexToBytes(const char* hex, uint8_t* bytes, size_t len);
static String bytesToHex(const uint8_t* bytes, size_t len);

// ==================== 配网状态日志（仅串口输出） ====================

void logProvisioningStatus(const String& line1, const String& line2) {

  if (line2.length() > 0) {

  }
  Serial.println();
}

// ==================== NVS 存储 ====================

/**
 * 从 NVS 加载配网信息
 * @return true = 已有配网记录, false = 首次使用
 */
bool loadFromNVS() {
  Preferences prefs;
  if (!prefs.begin(NVS_NS, true)) {
    Serial.println("[NVS] 无法打开 NVS 命名空间（只读）");
    return false;
  }

  String ssid = prefs.getString(NVS_KEY_SSID, "");
  String pwd  = prefs.getString(NVS_KEY_PWD, "");
  String aesB64 = prefs.getString(NVS_KEY_AES, "");
  String gwIP  = prefs.getString(NVS_KEY_GW, "");
  String devId = prefs.getString(NVS_KEY_DEV_ID, "");

  prefs.end();

  if (ssid.length() == 0 || pwd.length() == 0 || aesB64.length() == 0 || gwIP.length() == 0) {
    Serial.println("[NVS] 未找到完整配网记录，进入 BLE 配网模式");
    return false;
  }

  wifiSSID      = ssid;
  wifiPassword  = pwd;
  aesKeyBase64  = aesB64;
  gatewayIP     = gwIP;
  if (devId.length() > 0) {
    deviceId = devId;
  }

  decodeAesKeyFromBase64(aesB64);
  if (!aesKeyFromProvisioning) return false;

  Serial.println("[NVS] 已加载配网信息:");



  Serial.println("  AES Key:   (已加载, 不打印)");
  return true;
}

/**
 * 保存配网信息到 NVS
 */
void saveToNVS(const String& ssid, const String& pwd, const String& aesB64, const String& gwIP) {
  Preferences prefs;
  if (!prefs.begin(NVS_NS, false)) {
    Serial.println("[NVS] 无法打开 NVS 命名空间（读写）");
    return;
  }

  prefs.putString(NVS_KEY_SSID, ssid);
  prefs.putString(NVS_KEY_PWD, pwd);
  prefs.putString(NVS_KEY_AES, aesB64);
  prefs.putString(NVS_KEY_GW, gwIP);
  prefs.putString(NVS_KEY_DEV_ID, deviceId);

  prefs.end();
  Serial.println("[NVS] 配网信息已保存");
}

/**
 * 从 Base64 解码 AES-256 密钥到 aesKeyDynamic[32]
 * 使用 ESP-IDF mbedtls 内置的 base64 解码
 */
void decodeAesKeyFromBase64(const String& b64) {
  size_t outLen = 0;
  int ret = mbedtls_base64_decode(aesKeyDynamic, 32, &outLen,
              (const unsigned char*)b64.c_str(), b64.length());
  if (ret != 0 || outLen != 32 || b64.length() != 44) {
    Serial.printf("[AES] Base64 解码失败 (ret=%d, len=%d), 密钥未初始化\n", ret, outLen);
    aesKeyFromProvisioning = false;
  } else {
    aesKeyFromProvisioning = true;
    Serial.printf("[AES] Base64 解码成功, 已加载 BLE 配网下发的 AES-256 密钥 (%u 字节)\n", outLen);
  }
}

/**
 * 获取当前使用的 AES 密钥指针
 * 仅支持 BLE 配网下发的动态密钥（AES_KEY_HEX 硬编码已移除）
 */
uint8_t* getEffectiveAesKey() {
  return aesKeyFromProvisioning ? aesKeyDynamic : nullptr;
}

// ==================== BLE 回调类 ====================

/**
 * 特征值 0xFF02 写入回调
 * 接收 APP 下发的配网数据 JSON:
 * {"ssid":"...","pwd":"...","token":"...","aes_key":"<Base64>","gateway_ip":"...","device_id":"light_XXXX"}
 */
class ProvisionWriteCallback : public BLECharacteristicCallbacks {
  void onWrite(BLECharacteristic* pCharacteristic) override {
    String value = pCharacteristic->getValue().c_str();
    Serial.println("[BLE] 正在处理配网参数");

    // 解析 JSON
    StaticJsonDocument<512> doc;
    DeserializationError err = deserializeJson(doc, value);
    if (err) {

      bleStatusMessage = "{\"code\":400,\"msg\":\"Invalid JSON format\"}";
      return;
    }

    const char* ssid      = doc["ssid"]  | "";
    const char* pwd       = doc["pwd"]   | "";

    const char* aesKeyB64 = doc["aes_key"] | "";
    const char* gwIP      = doc["gateway_ip"] | "";
    const char* devId     = doc["device_id"] | "";

    // 校验必填字段
    if (strlen(ssid) == 0 || strlen(pwd) == 0 || strlen(aesKeyB64) == 0 || strlen(gwIP) == 0) {

      bleStatusMessage = "{\"code\":400,\"msg\":\"Missing required fields\"}";
      // 通过 0xFF03 通知失败
      if (pCharNotify) {
        pCharNotify->setValue(bleStatusMessage.c_str());
        pCharNotify->notify();
      }
      return;
    }

    decodeAesKeyFromBase64(String(aesKeyB64));
    if (!aesKeyFromProvisioning) {
      if (pCharNotify) {
        pCharNotify->setValue("{\"code\":400,\"msg\":\"Invalid key\"}");
        pCharNotify->notify();
      }
      return;
    }

    // 保存到运行时变量
    wifiSSID      = String(ssid);
    wifiPassword  = String(pwd);
    aesKeyBase64  = String(aesKeyB64);
    gatewayIP     = String(gwIP);

    // 若 APP 下发了 device_id，使用下发值替代默认值
    if (strlen(devId) > 0) {
      String nextId = String(devId);
      if (nextId != deviceId) {

        deviceId = nextId;
      }
    }



    // 立即通过 Notify 告知 APP 凭证已接收
    if (pCharNotify) {
      String ack = "{\"code\":202,\"msg\":\"Credentials received, connecting WiFi...\"}";
      pCharNotify->setValue(ack.c_str());
      pCharNotify->notify();
      Serial.println("[BLE] → 0xFF03 Notify (ACK): 凭证已接收，异步连接 WiFi");
      delay(500);
    }

    // 停止 BLE 广播释放射频资源（ESP32 BLE/WiFi 共享 2.4G 射频）
    if (pBLEServer) {
      pBLEServer->getAdvertising()->stop();
      Serial.println("[BLE] 广播已停止，准备释放射频资源");
    }
    delay(100);

    // 设置标志位，由 loop() 执行 WiFi 连接
    pendingSSID = wifiSSID;
    pendingPWD  = wifiPassword;
    pendingAES  = aesKeyBase64;
    pendingGW   = gatewayIP;
    pendingWiFiConnect = true;

    delay(200);
  }
};

/**
 * 设备连接状态回调
 */
class ProvisionServerCallback : public BLEServerCallbacks {
  void onConnect(BLEServer* pServer) override {
    bleDeviceConnected = true;
    Serial.println("[BLE] 客户端已连接");
  }

  void onDisconnect(BLEServer* pServer) override {
    bleDeviceConnected = false;
    Serial.println("[BLE] 客户端已断开, 重新开始广播");
    pServer->startAdvertising();
  }
};

// ==================== BLE 配网初始化 ====================

/**
 * 启动 BLE 配网服务
 * 广播名: SmartHome_Light_XXXX (XXXX = chipId 后 4 位)
 */
void startBLEProvisioning() {
  String bleName = getBLEDeviceName();


  BLEDevice::init(bleName.c_str());

  // 创建 BLE 服务器
  pBLEServer = BLEDevice::createServer();
  pBLEServer->setCallbacks(new ProvisionServerCallback());

  // 创建配网服务 (0xFF01)
  BLEService* pService = pBLEServer->createService(BLE_SERVICE_UUID);

  // 创建下发通道特征值 (0xFF02) - Write
  pCharWrite = pService->createCharacteristic(
    BLE_CHAR_WRITE_UUID,
    BLECharacteristic::PROPERTY_WRITE
  );
  pCharWrite->setCallbacks(new ProvisionWriteCallback());

  // 创建状态通道特征值 (0xFF03) - Notify
  pCharNotify = pService->createCharacteristic(
    BLE_CHAR_NOTIFY_UUID,
    BLECharacteristic::PROPERTY_NOTIFY
  );
  pCharNotify->addDescriptor(new BLE2902());

  // 启动服务
  pService->start();

  // 配置广播
  BLEAdvertising* pAdvertising = BLEDevice::getAdvertising();
  pAdvertising->addServiceUUID(BLE_SERVICE_UUID);
  pAdvertising->setScanResponse(true);
  pAdvertising->setMinPreferred(0x06);  // 最小连接间隔 (7.5ms)
  pAdvertising->setMaxPreferred(0x12);  // 最大连接间隔 (22.5ms)
  BLEDevice::startAdvertising();

  Serial.println("[BLE] 广播已启动, 等待 APP 连接...");
}

/**
 * 获取 BLE 广播名: SmartHome_Light_XXXX
 * XXXX = chipId 后 4 位大写十六进制
 */
String getBLEDeviceName() {
  uint64_t chipId = ESP.getEfuseMac();
  uint16_t shortId = (uint16_t)(chipId & 0xFFFF);
  char suffix[5];
  sprintf(suffix, "%04X", shortId);
  return "SmartHome_Light_" + String(suffix);
}

// ==================== 初始化 ====================

void setup() {
  if (!CA_CERT || strlen(CA_CERT) <= 64) {
    Serial.begin(115200);
    Serial.println("[TLS] Missing CA. Provision certificates and rebuild.");
    for (;;) delay(1000);
  }
  Serial.begin(115200);
  delay(1000);

  Serial.println("============================================");
  Serial.println("  智能灯控制器 - ESP32 + 继电器输出端LED模拟家用灯 (BLE配网+安全传输版)");
  Serial.println("============================================");

  // 初始化 GPIO (仅继电器控制引脚, LED 在继电器输出端无需 GPIO)
  pinMode(RELAY_PIN, OUTPUT);
  digitalWrite(RELAY_PIN, RELAY_OFF);   // 默认关灯 (继电器断开)
  Serial.printf("[硬件] 继电器控制引脚 GPIO%d, 初始状态: 关灯 (继电器断开, LED 灭)\n",
    RELAY_PIN);

  // 初始化 PIR/红外避障模块引脚
  pinMode(PIR_PIN, INPUT);


  // BOOT 按键初始化（GPIO0，上拉，按下为 LOW）
  pinMode(BOOT_BUTTON_PIN, INPUT_PULLUP);

  // ── 步骤 0: 上电 5 秒内长按 BOOT 键 ≥ 3 秒 → 清除 NVS 配网记录 ──
  logProvisioningStatus("SmartHome Light", "Hold BOOT 3s to reset");

  bool bootPressed = false;
  bool nvsCleared = false;
  unsigned long pressStart = 0;
  const unsigned long BOOT_WINDOW_MS = 5000;

  unsigned long startMs = millis();
  while (millis() - startMs < BOOT_WINDOW_MS) {
    if (digitalRead(BOOT_BUTTON_PIN) == LOW) {
      if (!bootPressed) {
        bootPressed = true;
        pressStart = millis();
        Serial.println("[BTN] BOOT 键按下...");
      }
    } else {
      if (bootPressed) {
        unsigned long held = millis() - pressStart;
        Serial.printf("[BTN] BOOT 键松开，持续: %lu ms\n", held);
        if (held >= BOOT_LONG_PRESS_MS) {
          nvsCleared = true;
          Preferences prefs;
          prefs.begin(NVS_NS, false);
          prefs.clear();
          prefs.end();
          Serial.println("[NVS] BOOT 键长按 ≥ 3s，配网记录已清除，即将重启...");
          logProvisioningStatus("NVS Cleared!", "Restarting...");
          delay(500);
          ESP.restart();
        }
        bootPressed = false;
        break;
      }
    }
    delay(50);
  }

  // 窗口结束仍在按住 → 检查是否已达阈值，等松手后重启
  if (bootPressed) {
    unsigned long held = millis() - pressStart;
    if (held >= BOOT_LONG_PRESS_MS) {
      nvsCleared = true;
      Preferences prefs;
      prefs.begin(NVS_NS, false);
      prefs.clear();
      prefs.end();
      Serial.println("[NVS] BOOT 键持续长按，配网记录已清除。等待松手...");
      logProvisioningStatus("NVS Cleared!", "Release BOOT");
      while (digitalRead(BOOT_BUTTON_PIN) == LOW) { delay(50); }
      Serial.println("[NVS] BOOT 键已松开，即将重启进入 BLE 配网模式...");
      delay(500);
      ESP.restart();
    }
  }

  // ── 步骤 1: 尝试从 NVS 加载配网信息 ──
  provisioned = loadFromNVS();

  // ── 步骤 2: 分支处理 ──
  if (provisioned) {
    // ===== 已配网：直接连接 WiFi + MQTTS =====
    Serial.println("[配网] 已有配网记录，跳过 BLE");


    // 构建 Topic
    topic_cmd    = "smarthome/device/" + deviceId + "/cmd";
    topic_state  = "smarthome/device/" + deviceId + "/state";
    topic_status = "smarthome/device/" + deviceId + "/status";

    // 连接 WiFi
    connectWiFiProvisioned();

    // 若配网密钥解码失败，AES 加解密将不可用
    if (!aesKeyFromProvisioning) {
      Serial.println("[AES] ⚠️ 配网密钥无效，AES 加解密将不可用！请重新 BLE 配网。");
    }

    // 配置 TLS
    wifiClient.setCACert(CA_CERT);

    // 配置 MQTT（使用配网下发的 gatewayIP）
    mqttClient.setBufferSize(768);       // 与 MQTT_MAX_PACKET_SIZE 对齐
    mqttClient.setServer(gatewayIP.c_str(), MQTT_PORT);
    mqttClient.setCallback(mqttCallback);
    mqttClient.setKeepAlive(30);

    // 连接 MQTT
    connectMQTT();

  } else {
    // ===== 未配网：启动 BLE 配网模式 =====
    Serial.println("[配网] 未找到配网记录，进入 BLE 配网模式");
    logProvisioningStatus("BLE Config", getBLEDeviceName());

    // 构建默认 Topic（使用默认 deviceId）
    topic_cmd    = "smarthome/device/" + deviceId + "/cmd";
    topic_state  = "smarthome/device/" + deviceId + "/state";
    topic_status = "smarthome/device/" + deviceId + "/status";

    // 启动 BLE 配网服务
    startBLEProvisioning();

    // 等待 BLE 配网完成（阻塞等待，带超时）
    unsigned long bleStartTime = millis();
    while (!bleProvisionDone) {
      // 处理 BLE 写入回调中触发的异步 WiFi 连接
      if (pendingWiFiConnect) {
        pendingWiFiConnect = false;

        logProvisioningStatus("Connecting...", String("WiFi: ") + pendingSSID);


        // 停止 BLE 广播释放射频资源
        if (pBLEServer) {
          pBLEServer->getAdvertising()->stop();
          Serial.println("[BLE] 广播已停止");
        }
        delay(100);

        WiFi.begin(pendingSSID.c_str(), pendingPWD.c_str());
        WiFi.setAutoReconnect(true);
        WiFi.persistent(false);

        int wifiAttempts = 0;
        while (WiFi.status() != WL_CONNECTED && wifiAttempts < 40) {
          delay(500);
          Serial.print(".");
          wifiAttempts++;
        }

        if (WiFi.status() == WL_CONNECTED) {
          String localIP = WiFi.localIP().toString();


          // 保存到 NVS
          saveToNVS(pendingSSID, pendingPWD, pendingAES, pendingGW);
          logProvisioningStatus("WiFi OK!", localIP);

          // 完全释放 BLE 栈
          BLEDevice::deinit(false);
          Serial.println("[BLE] BLE 栈已释放，WiFi 独占射频");

          delay(1000);

          bleProvisionDone = true;
          provisioned = true;
          break;
        } else {
          Serial.println("\n[WiFi] BLE 配网 WiFi 连接失败");
          logProvisioningStatus("WiFi Failed!", "");
          // 重新广播等待 APP 重试
          if (pBLEServer) {
            pBLEServer->startAdvertising();
          }
        }
      }

      delay(100);

      // 超时保护（5 分钟），超时后重启
      if (millis() - bleStartTime > 300000) {
        Serial.println("[BLE] 配网超时，重启设备...");
        delay(1000);
        ESP.restart();
      }
    }

    // BLE 配网完成：构建 Topic（使用更新后的 deviceId）
    topic_cmd    = "smarthome/device/" + deviceId + "/cmd";
    topic_state  = "smarthome/device/" + deviceId + "/state";
    topic_status = "smarthome/device/" + deviceId + "/status";

    Serial.println("[配网] BLE 配网完成，继续初始化 MQTTS 连接...");



    // 配置 TLS
    wifiClient.setCACert(CA_CERT);

    // 配置 MQTT（使用 BLE 下发的 gatewayIP）
    mqttClient.setBufferSize(768);
    mqttClient.setServer(gatewayIP.c_str(), MQTT_PORT);
    mqttClient.setCallback(mqttCallback);
    mqttClient.setKeepAlive(30);

    // 连接 MQTT
    connectMQTT();
  }


  Serial.println("[配网] MQTTS 端口:   " + String(MQTT_PORT));



  Serial.println("============================================");
}

// ==================== 主循环 ====================

void loop() {
  // ---- 异步 WiFi 连接（BLE 配网触发） ----
  if (pendingWiFiConnect) {
    pendingWiFiConnect = false;

    logProvisioningStatus("Connecting...", String("WiFi: ") + pendingSSID);


    // 停止 BLE 广播释放射频资源
    if (pBLEServer) {
      pBLEServer->getAdvertising()->stop();
      Serial.println("[BLE] 广播已停止，释放射频资源");
    }
    delay(100);

    WiFi.begin(pendingSSID.c_str(), pendingPWD.c_str());
    WiFi.setAutoReconnect(true);
    WiFi.persistent(false);

    int attempts = 0;
    while (WiFi.status() != WL_CONNECTED && attempts < 40) {
      delay(500);
      Serial.print(".");
      attempts++;
    }

    if (WiFi.status() != WL_CONNECTED) {
      Serial.println("\n[WiFi] BLE 配网 WiFi 连接失败");
      logProvisioningStatus("WiFi Failed!", "");
      // 重启 BLE 广播供 APP 重试
      pendingWiFiConnect = false;
      bleDeviceConnected = false;
      bleProvisionDone = false;
      provisioned = false;
      pBLEServer->startAdvertising();
      return;
    }

    Serial.println("\n[WiFi] 连接成功!");
    String localIP = WiFi.localIP().toString();


    // 保存到 NVS
    saveToNVS(pendingSSID, pendingPWD, pendingAES, pendingGW);
    logProvisioningStatus("WiFi OK!", localIP);

    // 完全释放 BLE 栈
    BLEDevice::deinit(false);
    Serial.println("[BLE] BLE 栈已释放，WiFi 独占射频");

    delay(1000);

    bleProvisionDone = true;
    provisioned = true;
    return;  // 回到 loop() 下一轮，进入 MQTT 初始化
  }

  // ---- BLE 配网完成后的 MQTT 初始化（仅执行一次） ----
  if (provisioned && !deviceOnline) {
    // 使用最新的 deviceId 重建 topic
    topic_cmd    = "smarthome/device/" + deviceId + "/cmd";
    topic_state  = "smarthome/device/" + deviceId + "/state";
    topic_status = "smarthome/device/" + deviceId + "/status";

    Serial.println("[配网] BLE 配网完成，初始化 MQTTS 连接...");



    // 配置 TLS
    wifiClient.setCACert(CA_CERT);

    // 配置 MQTT
    mqttClient.setBufferSize(768);
    mqttClient.setServer(gatewayIP.c_str(), MQTT_PORT);
    mqttClient.setCallback(mqttCallback);
    mqttClient.setKeepAlive(30);

    connectMQTT();
  }

  // ---- 正常运行：MQTT 保持连接 + PIR 轮询 ----
  if (WiFi.status() == WL_CONNECTED) {
    if (!mqttClient.connected()) {
      connectMQTT();
    }
    mqttClient.loop();

    // ---- PIR 红外检测模块轮询（⚠️ 当前使用红外避障模块暂代） ----
    if (autoMode == 1) {
      int newPirState = (digitalRead(PIR_PIN) == PIR_TRIGGERED) ? 1 : 0;
      if (newPirState != pirTriggered) {
        pirTriggered = newPirState;

        applyLightState();
        // 主动上报状态变化
        publishState("", 200, "pir_triggered");
      }
    }
  } else {
    delay(1000);
  }
}

// ==================== WiFi 连接（已配网模式） ====================

void connectWiFiProvisioned() {
  WiFi.setAutoReconnect(true);
  WiFi.persistent(false);

  WiFi.begin(wifiSSID.c_str(), wifiPassword.c_str());

  int attempts = 0;
  while (WiFi.status() != WL_CONNECTED && attempts < 40) {
    delay(500);
    Serial.print(".");
    attempts++;
  }

  if (WiFi.status() == WL_CONNECTED) {
    Serial.println("\n[WiFi] 连接成功!");

  } else {
    Serial.println("\n[WiFi] 首次连接失败，将后台重试");
  }
}

// ==================== MQTT 连接 ====================

void connectMQTT() {
  unsigned long start = millis();
  while (!mqttClient.connected()) {


    // 构建 LWT payload
    StaticJsonDocument<128> lwtDoc;
    lwtDoc["status"]    = "offline";
    lwtDoc["timestamp"] = getTimestamp();
    String lwtPayload;
    serializeJson(lwtDoc, lwtPayload);
    lwtPayload = aesEncrypt(lwtPayload);
    if (!lwtPayload.length()) {
      Serial.println("[AES] 无法生成遗嘱消息");
      delay(3000);
      continue;
    }

    if (mqttClient.connect(
          deviceId.c_str(),
          NULL, NULL,
          topic_status.c_str(), 1, true, lwtPayload.c_str()
        )) {
      Serial.println("[MQTTS] TLS 连接成功!");

      // 订阅控制指令
      mqttClient.subscribe(topic_cmd.c_str(), 1);


      // 发送上线声明（覆盖 LWT）
      publishStatus("online");

      deviceOnline = true;

      // 上线后立即上报一次当前状态
      publishState("", 200, "init");
      return;
    }

    Serial.printf("[MQTTS] TLS 连接失败, rc=%d\n", mqttClient.state());

    if (millis() - start > 10000) {
      Serial.println("[MQTT] 连接超时，稍后重试");
      return;
    }
    delay(3000);
  }
}

// ==================== MQTT 回调 ====================

void mqttCallback(char* topic, byte* payload, unsigned int length) {
  // 仅处理 cmd topic
  if (String(topic) != topic_cmd) return;

  // 转为字符串
  char buffer[1024];  // 增大缓冲区容纳加密载荷
  unsigned int copyLen = length < sizeof(buffer) - 1 ? length : sizeof(buffer) - 1;
  memcpy(buffer, payload, copyLen);
  buffer[copyLen] = '\0';

  Serial.printf("[MQTTS] ← 收到消息 (%u 字节)\n", length);

  // ===== 步骤 1: 尝试 AES-GCM 解密 =====
  String plaintext = aesDecrypt(buffer);
  if (plaintext.length() > 0) {
    Serial.println("[AES] 解密成功");
    strncpy(buffer, plaintext.c_str(), sizeof(buffer) - 1);
    buffer[sizeof(buffer) - 1] = '\0';
  } else {
    Serial.println("[AES] 拒绝未通过验证的指令");
    return;
  }



  // 解析 JSON
  StaticJsonDocument<384> doc;
  DeserializationError err = deserializeJson(doc, buffer);
  if (err) {

    publishState("unknown", 400, "无效的 JSON 格式");
    return;
  }

  const char* msgId  = doc["msg_id"]  | "";
  const char* action = doc["action"]  | "";

  if (strlen(action) == 0) {
    publishState(msgId, 400, "缺少 action 字段");
    return;
  }

  JsonObject params = doc["params"].as<JsonObject>();
  handleCommand(msgId, action, params);
}

// ==================== 指令处理 ====================

void handleCommand(const String& msgId, const String& action, JsonObject params) {
  if (action == "set_power") {
    // 获取参数
    if (!params.containsKey("power_state")) {
      publishState(msgId, 400, "缺少 power_state 参数");
      return;
    }

    int powerState = params["power_state"];

    // 参数校验
    if (powerState != 0 && powerState != 1) {
      publishState(msgId, 400, "power_state 必须为 0 或 1");
      return;
    }

    // 设置手动开关值并应用灯光状态
    setManualPower(powerState);

    // 返回成功 ACK
    publishState(msgId, 200, "success");

  } else if (action == "set_auto_mode") {
    // 获取参数
    if (!params.containsKey("auto_mode")) {
      publishState(msgId, 400, "缺少 auto_mode 参数");
      return;
    }

    int mode = params["auto_mode"];

    // 参数校验
    if (mode != 0 && mode != 1) {
      publishState(msgId, 400, "auto_mode 必须为 0 或 1");
      return;
    }

    // 设置自动模式并应用灯光状态
    setAutoMode(mode);

    // 返回成功 ACK
    publishState(msgId, 200, "success");

  } else {
    publishState(msgId, 400, "未知的 action: " + action);
  }
}

// ==================== 灯光控制（三级优先级：手动开关 > 自动模式 > PIR 检测） ====================

/**
 * 设置手动开关值（最高优先级）
 * 当 manualPower = 1 时，无论自动模式和 PIR 状态如何，灯常亮
 */
void setManualPower(int power) {
  const char* statusText = (power == 1) ? "手动开灯" : "手动关灯";

  manualPower = power;
  applyLightState();
}

/**
 * 设置自动模式开关
 * autoMode = 1 时，在手动关灯状态下，由 PIR 实现"人来灯亮、人走灯灭"
 * autoMode = 0 时，恢复纯手动控制
 */
void setAutoMode(int mode) {
  const char* statusText = (mode == 1) ? "开启自动模式" : "关闭自动模式";

  autoMode = mode;

  // 关闭自动模式时清除 PIR 触发状态
  if (mode == 0) {
    pirTriggered = 0;
  }

  applyLightState();
}

/**
 * 根据三级优先级计算继电器实际状态并执行
 * 优先级: manualPower (手动开关) > autoMode (自动模式) > PIR (红外检测)
 *
 * 真值表:
 *   manualPower=1, 任意       → 灯亮（强制）
 *   manualPower=0, auto=0     → 灯灭（手动关灯）
 *   manualPower=0, auto=1, PIR=1 → 灯亮（自动亮灯）
 *   manualPower=0, auto=1, PIR=0 → 灯灭（自动灭灯）
 */
void applyLightState() {
  int effectivePower;

  if (manualPower == 1) {
    effectivePower = 1;  // 手动开灯，最高优先级，强制亮灯
  } else if (autoMode == 1 && pirTriggered == 1) {
    effectivePower = 1;  // 自动模式 + PIR 检测到人 → 亮灯
  } else {
    effectivePower = 0;  // 灭灯
  }

  // 驱动继电器
  if (effectivePower == 1) {
    digitalWrite(RELAY_PIN, RELAY_ON);    // 继电器吸合 → LED 亮
  } else {
    digitalWrite(RELAY_PIN, RELAY_OFF);   // 继电器断开 → LED 灭
  }


}

// ==================== 状态上报 ====================

/**
 * 上报设备状态（/state）
 */
void publishState(const String& replyToMsgId, int code, const String& msg) {
  StaticJsonDocument<320> doc;
  doc["reply_to_msg_id"] = replyToMsgId;
  doc["code"]    = code;
  doc["msg"]     = msg;
  doc["timestamp"] = getTimestamp();

  JsonObject stateObj = doc.createNestedObject("state");
  stateObj["power_state"]  = manualPower;
  stateObj["auto_mode"]     = autoMode;
  stateObj["pir_triggered"] = pirTriggered;

  String payload;
  serializeJson(doc, payload);

  // AES-GCM 加密
  String encrypted = aesEncrypt(payload);
  if (encrypted.length() > 0) {
    bool retained = (replyToMsgId.length() == 0);
    mqttClient.publish(topic_state.c_str(), encrypted.c_str(), retained);

  } else {
    Serial.println("[AES] 状态加密失败，已取消发送");
  }
}

/**
 * 上报在线/离线状态（/status）
 */
void publishStatus(const String& status) {
  StaticJsonDocument<192> doc;
  doc["status"]    = status;
  doc["timestamp"] = getTimestamp();



  String payload;
  serializeJson(doc, payload);

  String encrypted = aesEncrypt(payload);
  if (encrypted.length()) mqttClient.publish(topic_status.c_str(), encrypted.c_str(), true);
  else Serial.println("[AES] 在线状态加密失败");

}

// ==================== 工具函数 ====================

unsigned long long getTimestamp() {
  return (unsigned long long)millis();
}

// ==================== AES-GCM 加解密 ====================

#define MAX_PT_LEN 320   // 最大明文长度

// ---- HEX 编解码辅助 ----

static uint8_t hexCharToByte(char c) {
  if (c >= '0' && c <= '9') return c - '0';
  if (c >= 'a' && c <= 'f') return c - 'a' + 10;
  if (c >= 'A' && c <= 'F') return c - 'A' + 10;
  return 0;
}

static void hexToBytes(const char* hex, uint8_t* bytes, size_t len) {
  for (size_t i = 0; i < len; i++) {
    bytes[i] = (hexCharToByte(hex[2 * i]) << 4) | hexCharToByte(hex[2 * i + 1]);
  }
}

static String bytesToHex(const uint8_t* bytes, size_t len) {
  String result = "";
  char buf[3];
  for (size_t i = 0; i < len; i++) {
    sprintf(buf, "%02x", bytes[i]);
    result += buf;
  }
  return result;
}

/**
 * AES-256-GCM 加密
 */
String aesEncrypt(const String& plaintext) {
  if (!aesKeyFromProvisioning) return "";
  size_t ptLen = plaintext.length();
  if (ptLen == 0 || ptLen > MAX_PT_LEN) return "";

  uint8_t iv[12];
  for (int i = 0; i < 12; i++) iv[i] = esp_random() & 0xFF;

  uint8_t ciphertext[MAX_PT_LEN];
  uint8_t tag[16];

  uint8_t* key = getEffectiveAesKey();  // 优先使用配网下发密钥

  mbedtls_gcm_context gcm;
  mbedtls_gcm_init(&gcm);
  int ret = mbedtls_gcm_setkey(&gcm, MBEDTLS_CIPHER_ID_AES, key, 256);
  if (ret != 0) { mbedtls_gcm_free(&gcm); return ""; }
  ret = mbedtls_gcm_crypt_and_tag(&gcm, MBEDTLS_GCM_ENCRYPT,
      ptLen, iv, 12, NULL, 0,
      (const uint8_t*)plaintext.c_str(), ciphertext, 16, tag);
  mbedtls_gcm_free(&gcm);
  if (ret != 0) return "";

  StaticJsonDocument<768> doc;
  doc["ciphertext"] = bytesToHex(ciphertext, ptLen);
  doc["iv"]         = bytesToHex(iv, 12);
  doc["authTag"]    = bytesToHex(tag, 16);

  String result;
  serializeJson(doc, result);
  return result;
}

/**
 * AES-256-GCM 解密
 */
String aesDecrypt(const char* jsonStr) {
  if (!aesKeyFromProvisioning) return "";
  StaticJsonDocument<768> doc;
  DeserializationError err = deserializeJson(doc, jsonStr);
  if (err) return "";

  const char* ctHex  = doc["ciphertext"];
  const char* ivHex  = doc["iv"];
  const char* tagHex = doc["authTag"];
  if (!ctHex || !ivHex || !tagHex) return "";

  size_t ctLen = strlen(ctHex) / 2;
  if (ctLen == 0 || ctLen > MAX_PT_LEN) return "";

  uint8_t ciphertext[MAX_PT_LEN];
  uint8_t iv[12];
  uint8_t tag[16];
  hexToBytes(ctHex, ciphertext, ctLen);
  hexToBytes(ivHex, iv, 12);
  hexToBytes(tagHex, tag, 16);

  uint8_t plaintext[MAX_PT_LEN + 1];

  uint8_t* key = getEffectiveAesKey();  // 优先使用配网下发密钥

  mbedtls_gcm_context gcm;
  mbedtls_gcm_init(&gcm);
  mbedtls_gcm_setkey(&gcm, MBEDTLS_CIPHER_ID_AES, key, 256);
  int ret = mbedtls_gcm_auth_decrypt(&gcm, ctLen, iv, 12, NULL, 0,
      tag, 16, ciphertext, plaintext);
  mbedtls_gcm_free(&gcm);
  if (ret != 0) {
    Serial.printf("[AES] 解密/AuthTag 验证失败: %d (可能被篡改或密钥不匹配)\n", ret);
    return "";
  }

  plaintext[ctLen] = '\0';
  return String((char*)plaintext);
}