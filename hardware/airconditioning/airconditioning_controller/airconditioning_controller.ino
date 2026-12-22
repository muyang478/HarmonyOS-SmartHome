/**
 * 智能空调模拟控制器 - ESP32 固件 (OLED 显示, BLE 配网, 安全传输版)
 * ============================================
 * 硬件平台:   ESP32 Dev Module
 * 显示模块:   OLED SSD1306 128x64 (I2C, SDA=21, SCL=22)

 * 安全通信:   MQTTS (TLS 1.2, 端口 8883) + AES-256-GCM 数据加密
 * 设备 ID:    由 APP 通过 BLE 配网下发，格式 air_conditioner_{MAC后四位}（如 air_conditioner_5020）
 * 功能:       ESP32 直接模拟空调, OLED 实时显示状态, JSON 直驱, LWT 在线监控
 * 认证方式:   烧录 CA 根证书实现单向 TLS 认证 (验证 Broker 身份)
 * ============================================
 *

 *   1. 开机检测 NVS 中是否已保存配网信息
 *   2. 未配网 → 启动 BLE 广播 "SmartHome_AC_XXXX"，等待 APP 下发凭证
 *   3. APP 通过特征值 0xFF02 写入 {ssid,pwd,token,aes_key,gateway_ip}
 *   4. ESP32 连接 WiFi → 存储凭证到 NVS → 通过 0xFF03 通知 APP 结果
 *   5. 已配网 → 直接从 NVS 加载凭证，跳过 BLE，连接 WiFi + MQTTS
 *
 * 依赖库 (Arduino Library Manager):
 *   - PubSubClient        by Nick O'Leary    (MQTT 客户端)
 *   - ArduinoJson         by Benoit Blanchon (JSON 解析与构建, v6.x)
 *   - oledfont.h          中景园 OLED 字库   (项目自带, 无需安装)
 *   - ESP32 BLE Arduino   (ESP32 核心自带)
 *   - Preferences          (ESP32 核心自带, NVS 存储)
 *
 * 硬件接线:
 *   - OLED SDA → GPIO21
 *   - OLED SCL → GPIO22
 *   - OLED VCC → 3.3V
 *   - OLED GND → GND
 *   (I2C 版本仅需 4 根线, 无需连接 RES)
 *
 * 烧录前修改:
 *   - 首次烧录无需修改任何配置，WiFi/密钥/gateway_ip 均通过 BLE 配网动态下发
 *   - DEVICE_ID 由 APP 通过 BLE 配网下发，格式为 air_conditioner_{MAC后四位}
 *   - CA 根证书在 common/certs.h 中统一维护
 */

// ── 固件体积优化 ──
#define MQTT_MAX_PACKET_SIZE 768               // AES-GCM 加密载荷足够，减少 ~256B RAM
#define ARDUINOJSON_ENABLE_STD_STRING 0         // 禁用 std::string 支持，减少 Flash
#define ARDUINOJSON_ENABLE_ARDUINO_STRING 1     // 仅保留 Arduino String

#include <WiFi.h>
#include <WiFiClientSecure.h>
#include <PubSubClient.h>
#include <ArduinoJson.h>
#include <Wire.h>
#include <mbedtls/gcm.h>
#include <mbedtls/base64.h>
#include <BLEDevice.h>
#include <BLEServer.h>
#include <BLEUtils.h>
#include <BLE2902.h>
#include <Preferences.h>
#include "oledfont.h"

// 中景园 OLED 驱动使用的类型别名
typedef uint8_t  u8;
typedef uint16_t u16;
typedef uint32_t u32;

// OLED 命令/数据选择
#define OLED_CMD  0  // 写命令
#define OLED_DATA 1  // 写数据

// RES 引脚（I2C 版本 OLED 未连接 RES，仅定义占位）
#define OLED_RES 27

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
/** 默认设备 ID：仅作为 APP 未下发 device_id 时的回退值，格式应与 generateDeviceId() 一致 */
const char* DEFAULT_DEVICE_ID = "air_conditioner_fallback";

// MQTT Broker 端口（固定值，生产环境使用 MQTTS 8883）
const uint16_t MQTT_PORT = 8883;  // MQTTS (TLS 1.2) 安全端口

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

String topic_cmd;
String topic_state;
String topic_status;

// ==================== 全局对象 ====================

WiFiClientSecure wifiClient;
PubSubClient  mqttClient(wifiClient);

// 空调当前模拟状态（本地内存维护，断电丢失）
int     acPower       = 0;              // 0=关机, 1=开机
String  acMode        = "cool";         // cool / heat / dehumidify / fan / auto
int     acTemperature = 26;             // 设定温度 16~30
String  acFanSpeed    = "auto";         // auto / low / mid / high
String  acSwing       = "auto";         // auto / down / mid / up
bool    deviceOnline  = false;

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
void updateDisplay();
void publishState(const String& replyToMsgId, int code, const String& msg);
void publishStatus(const String& status);
unsigned long long getTimestamp();

// AES-GCM
String aesEncrypt(const String& plaintext);
String aesDecrypt(const char* jsonStr);
static uint8_t hexCharToByte(char c);
static void hexToBytes(const char* hex, uint8_t* bytes, size_t len);
static String bytesToHex(const uint8_t* bytes, size_t len);

// OLED 驱动函数声明（中景园 1.3" I2C OLED）
void OLED_WR_Byte(u8 dat, u8 mode);
void OLED_Set_Pos(u8 x, u8 y);
void OLED_Clear(void);
void OLED_ShowChar(u8 x, u8 y, u8 chr, u8 sizey);
void OLED_ShowString(u8 x, u8 y, const char *chr, u8 sizey);
void OLED_ShowNum(u8 x, u8 y, u32 num, u8 len, u8 sizey);
void OLED_Init(void);
u32  oled_pow(u8 m, u8 n);

// ==================== OLED 显示标签 ====================
// 注意：中景园 OLED 驱动使用 ASCII 字库 (asc2_1608)
// 中文标签仅用于串口输出，OLED 屏幕显示 ASCII 缩写

const char* modeLabel(const String& m) {
  if (m == "cool")       return "制冷";
  if (m == "heat")       return "制热";
  if (m == "dehumidify") return "除湿";
  if (m == "auto")       return "自动";
  if (m == "fan")        return "通风";
  return "未知";
}

const char* fanLabel(const String& f) {
  if (f == "auto") return "自动";
  if (f == "high") return "高";
  if (f == "low")  return "低";
  if (f == "mid")  return "中";
  return "未知";
}

const char* swingLabel(const String& s) {
  if (s == "auto") return "自动";
  if (s == "down") return "下";
  if (s == "mid")  return "中";
  if (s == "up")   return "上";
  return "未知";
}

// OLED 屏幕使用的 ASCII 缩写标签
const char* oledMode(const String& m) {
  if (m == "cool")       return "COOL";
  if (m == "heat")       return "HEAT";
  if (m == "dehumidify") return "DEHUM";
  if (m == "auto")       return "AUTO";
  if (m == "fan")        return "FAN";
  return "?";
}

const char* oledFan(const String& f) {
  if (f == "auto") return "AUTO";
  if (f == "high") return "HI";
  if (f == "mid")  return "MID";
  if (f == "low")  return "LO";
  return "?";
}

const char* oledSwing(const String& s) {
  if (s == "auto") return "AUTO";
  if (s == "down") return "DOWN";
  if (s == "mid")  return "MID";
  if (s == "up")   return "UP";
  return "?";
}

// ==================== OLED 显示更新 ====================

void updateDisplay() {
  OLED_Clear();

  if (!acPower) {
    // 关机状态：清空屏幕
    Serial.println("[OLED] 屏幕已关闭（空调关机）");
    return;
  }

  // ── 第 1 行：标题（8px 小字，page 0）──
  OLED_ShowString(0, 0, "== AC CONTROLLER ==", 8);

  // ── 分隔线（page 1 顶端 1 像素高）──
  OLED_Set_Pos(0, 1);
  for (u8 i = 0; i < 128; i++) {
    OLED_WR_Byte(0x80, OLED_DATA);  // 每列最高位亮 = 页顶细线
  }

  // ── 第 2 行：模式（16px 大字，pages 2-3）──
  {
    const char* mode = oledMode(acMode);
    u8 mx = 0;
    while (*mode) {
      OLED_ShowChar(mx, 2, *mode++, 16);
      mx += 8;
    }
  }

  // ── 第 3 行：温度（16px 大字，pages 4-5）──
  {
    char tempStr[6];
    sprintf(tempStr, "%dC", acTemperature);
    u8 tx = 0;
    for (u8 i = 0; tempStr[i] != '\0'; i++) {
      OLED_ShowChar(tx, 4, tempStr[i], 16);
      tx += 8;
    }
  }

  // ── 第 4 行：风速 + 风向（8px 小字，pages 6-7）──
  {
    char infoStr[32];
    sprintf(infoStr, "FAN:%s  SW:%s", oledFan(acFanSpeed), oledSwing(acSwing));
    OLED_ShowString(0, 6, infoStr, 8);
  }

  // 串口同步输出（中文不变）
  Serial.println("[OLED] 屏幕已刷新");

}

// ==================== OLED BLE 配网状态显示 ====================

/**
 * 配网状态日志输出（仅串口，不占用 OLED 屏幕）
 * OLED 屏幕仅用于显示空调实际运行参数（开关/模式/温度/风速/风向）
 */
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
 * {"ssid":"...","pwd":"...","token":"...","aes_key":"<Base64>","gateway_ip":"...","device_id":"air_conditioner_XXXX"}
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

    // 若 APP 下发了 device_id，使用下发值替代硬编码默认值
    // 关键：确保 ESP32 MQTT topic 中的 deviceId 与 APP 网关注册时一致
    if (strlen(devId) > 0) {
      String nextId = String(devId);
      if (nextId != deviceId) {

        deviceId = nextId;
      }
    }



    // 立即通过 Notify 告知 APP 凭证已接收（避免在 BLE 栈回调中阻塞）
    // WiFi 连接将在 loop() 中异步执行
    if (pCharNotify) {
      String ack = "{\"code\":202,\"msg\":\"Credentials received, connecting WiFi...\"}";
      pCharNotify->setValue(ack.c_str());
      pCharNotify->notify();
      Serial.println("[BLE] → 0xFF03 Notify (ACK): 凭证已接收，异步连接 WiFi");
      // 关键：Notify 后延迟 500ms 确保 BLE 栈完成数据发送，
      // 避免 WiFi.begin() 立即抢占射频导致 Notify 丢包
      delay(500);
    }

    // 在启动 WiFi 之前先停止 BLE 广播并释放射频资源
    // 关键：ESP32 BLE 和 WiFi 共享 2.4G 射频，BLE advertising 会抢占射频时隙，
    // 导致 TLS 握手丢包 → MBEDTLS_ERR_NET_CONNECT_FAILED → MQTT_CONNECT_FAILED (rc=-2)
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

    // WiFi.begin() 启动时会自动释放 BLE 射频资源，无需显式断开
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
    // 重新广播以等待新连接
    pServer->startAdvertising();
  }
};

// ==================== BLE 配网初始化 ====================

/**
 * 启动 BLE 配网服务
 * 广播名: SmartHome_AC_XXXX (XXXX = chipId 后 4 位)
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
 * 获取 BLE 广播名: SmartHome_AC_XXXX
 * XXXX = chipId 后 4 位大写十六进制
 */
String getBLEDeviceName() {
  uint64_t chipId = ESP.getEfuseMac();
  uint16_t shortId = (uint16_t)(chipId & 0xFFFF);
  char suffix[5];
  sprintf(suffix, "%04X", shortId);
  return "SmartHome_AC_" + String(suffix);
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
  Serial.println("  智能空调模拟控制器 - ESP32 + OLED (BLE配网+安全传输版)");
  Serial.println("============================================");

  // 初始化 I2C
  Wire.begin(21, 22);  // SDA=GPIO21, SCL=GPIO22 (ESP32 默认 I2C 引脚)
  Serial.println("[硬件] I2C 已初始化 (SDA=21, SCL=22)");

  // BOOT 按键初始化（GPIO0，上拉，按下为 LOW）
  pinMode(BOOT_BUTTON_PIN, INPUT_PULLUP);

  // 初始化 OLED（中景园 1.3" I2C OLED 驱动）
  OLED_Init();
  Serial.println("[硬件] OLED 中景园 1.3\" 初始化成功");

  // ── 步骤 0: 上电 5 秒内长按 BOOT 键 ≥ 3 秒 → 清除 NVS 配网记录 ──
  // 窗口 5s > 阈值 3s，给用户约 2s 反应时间按下按钮。
  // 必须等松手后才重启：GPIO0 是 ESP32 strapping pin，
  // GPIO0=LOW 时 restart 会进入下载模式而非正常运行。
  logProvisioningStatus("SmartHome AC", "Hold BOOT 3s to reset");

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


    // 显示启动状态
    logProvisioningStatus("Starting...", "WiFi: " + wifiSSID);

    // 构建 Topic
    topic_cmd    = "smarthome/device/" + deviceId + "/cmd";
    topic_state  = "smarthome/device/" + deviceId + "/state";
    topic_status = "smarthome/device/" + deviceId + "/status";

    // 连接 WiFi
    connectWiFiProvisioned();

    // 若配网密钥解码失败，AES 加解密将不可用（AES_KEY_HEX 已移除）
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

    // 初始化时上报当前默认状态（Retain）
    publishState("", 200, "init");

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
    // 注：BLE 服务运行在独立 FreeRTOS 任务中，onWrite 回调可在此阻塞期间触发。
    //     此处需手动处理 pendingWiFiConnect，因为 setup() 阻塞时 loop() 不会执行。
    unsigned long bleStartTime = millis();
    while (!bleProvisionDone) {
      // 处理 BLE 写入回调中触发的异步 WiFi 连接
      if (pendingWiFiConnect) {
        pendingWiFiConnect = false;

        logProvisioningStatus("Connecting...", String("WiFi: ") + pendingSSID);


          // 在启动 WiFi 之前先停止 BLE 广播并释放射频资源
          // 关键：ESP32 BLE 和 WiFi 共享 2.4G 射频，BLE advertising 会抢占射频时隙，
          // 导致 TLS 握手丢包 → MBEDTLS_ERR_NET_CONNECT_FAILED → MQTT_CONNECT_FAILED (rc=-2)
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

          // 完全释放 BLE 栈，确保 WiFi 独占射频（TLS 握手需要稳定连接）
          BLEDevice::deinit(false);
          Serial.println("[BLE] BLE 栈已释放，WiFi 独占射频");

          delay(1000);

          bleProvisionDone = true;
          provisioned = true;
          break;  // 跳出 BLE 等待循环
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
    mqttClient.setBufferSize(768);       // 与 MQTT_MAX_PACKET_SIZE 对齐
    mqttClient.setServer(gatewayIP.c_str(), MQTT_PORT);
    mqttClient.setCallback(mqttCallback);
    mqttClient.setKeepAlive(30);

    // 连接 MQTT
    connectMQTT();

    // 初始化时上报当前默认状态（Retain）
    publishState("", 200, "init");

    // 关闭 BLE 广播以节省资源（可选：保留 BLE 用于后续配网重置）
    // BLEDevice::deinit(false);  // 保留 BLE 但不广播（APP 仍可通过特征值重置配网）
  }

  // 显示初始状态
  updateDisplay();
}

// ==================== 主循环 ====================

void loop() {
  // ---- 异步 WiFi 连接（BLE 配网触发） ----
  if (pendingWiFiConnect) {
    pendingWiFiConnect = false;

    logProvisioningStatus("Connecting...", String("WiFi: ") + pendingSSID);


    // 停止 BLE 广播释放射频资源（ESP32 BLE/WiFi 共享 2.4G 射频）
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

    // 完全释放 BLE 栈，确保 WiFi 独占射频（TLS 握手需要稳定连接）
    BLEDevice::deinit(false);
    Serial.println("[BLE] BLE 栈已释放，WiFi 独占射频");

    delay(1000);

    bleProvisionDone = true;
    provisioned = true;
    return;  // 回到 loop() 下一轮，进入 MQTT 初始化
  }

  // ---- BLE 配网完成后的 MQTT 初始化（仅执行一次） ----
  if (provisioned && !deviceOnline) {
    // 使用最新的 deviceId 重建 topic（配网后 deviceId 可能已由 APP 下发更新）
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
    publishState("", 200, "init");
    updateDisplay();
  }

  if (WiFi.status() == WL_CONNECTED) {
    if (!mqttClient.connected()) {
      connectMQTT();
    }
    mqttClient.loop();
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
  if (String(topic) != topic_cmd) return;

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



  StaticJsonDocument<512> doc;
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

// ==================== 指令处理（JSON 直驱，无中间编码转换） ====================

void handleCommand(const String& msgId, const String& action, JsonObject params) {
  if (action == "set_ac") {

    // ---- power ----
    if (params.containsKey("power")) {
      int p = params["power"];
      if (p != 0 && p != 1) {
        publishState(msgId, 400, "power 必须为 0 或 1");
        return;
      }
      acPower = p;
    }

    // ---- mode ----
    if (params.containsKey("mode")) {
      const char* m = params["mode"];
      if (strcmp(m, "cool") != 0 && strcmp(m, "heat") != 0 &&
          strcmp(m, "dehumidify") != 0 && strcmp(m, "fan") != 0 &&
          strcmp(m, "auto") != 0) {
        publishState(msgId, 400, "mode 必须为 cool/heat/dehumidify/fan/auto");
        return;
      }
      acMode = m;
    }

    // ---- temperature ----
    if (params.containsKey("temperature")) {
      int t = params["temperature"];
      if (t < 16 || t > 30) {
        publishState(msgId, 400, "temperature 必须在 16~30 范围内");
        return;
      }
      acTemperature = t;
    }

    // ---- fan_speed ----
    if (params.containsKey("fan_speed")) {
      const char* f = params["fan_speed"];
      if (strcmp(f, "auto") != 0 && strcmp(f, "low") != 0 &&
          strcmp(f, "mid") != 0 && strcmp(f, "high") != 0) {
        publishState(msgId, 400, "fan_speed 必须为 auto/low/mid/high");
        return;
      }
      acFanSpeed = f;
    }

    // ---- swing ----
    if (params.containsKey("swing")) {
      const char* s = params["swing"];
      if (strcmp(s, "auto") != 0 && strcmp(s, "down") != 0 &&
          strcmp(s, "mid") != 0 && strcmp(s, "up") != 0) {
        publishState(msgId, 400, "swing 必须为 auto/down/mid/up");
        return;
      }
      acSwing = s;
    }

    // 直接使用 JSON params 更新完毕，刷新 OLED 显示
    updateDisplay();
    publishState(msgId, 200, "success");

  } else {
    publishState(msgId, 400, "未知的 action: " + action);
  }
}

// ==================== 状态上报 ====================

void publishState(const String& replyToMsgId, int code, const String& msg) {
  StaticJsonDocument<512> doc;
  if (replyToMsgId.length() > 0) {
    doc["reply_to_msg_id"] = replyToMsgId;
  }
  doc["code"]      = code;
  doc["msg"]       = msg;
  doc["timestamp"] = getTimestamp();

  JsonObject stateObj = doc.createNestedObject("state");
  stateObj["power"]       = acPower;
  stateObj["mode"]        = acMode;
  stateObj["temperature"] = acTemperature;
  stateObj["fan_speed"]   = acFanSpeed;
  stateObj["swing"]       = acSwing;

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

void publishStatus(const String& status) {
  StaticJsonDocument<512> doc;
  doc["status"]    = status;
  doc["timestamp"] = getTimestamp();



  String payload;
  serializeJson(doc, payload);

  String encrypted = aesEncrypt(payload);
  if (encrypted.length()) mqttClient.publish(topic_status.c_str(), encrypted.c_str(), true);
  else Serial.println("[AES] 在线状态加密失败");

}

// ==================== OLED 驱动函数（中景园 1.3" I2C OLED） ====================

// RES 引脚控制宏（I2C 版本未连接 RES，保留兼容）
#define OLED_RES_Clr() digitalWrite(OLED_RES, LOW)
#define OLED_RES_Set() digitalWrite(OLED_RES, HIGH)

// 向 SSD1306 写入一个字节
// mode: 0=命令, 1=数据
void OLED_WR_Byte(u8 dat, u8 mode) {
  Wire.beginTransmission(0x3c);
  if (mode) { Wire.write(0x40); }
  else      { Wire.write(0x00); }
  Wire.write(dat);
  Wire.endTransmission();
}

// 坐标设置：x=0~127, y=page 0~7
void OLED_Set_Pos(u8 x, u8 y) {
  x += 2;
  OLED_WR_Byte(0xb0 + y, OLED_CMD);
  OLED_WR_Byte(((x & 0xf0) >> 4) | 0x10, OLED_CMD);
  OLED_WR_Byte((x & 0x0f), OLED_CMD);
}

// 清屏
void OLED_Clear(void) {
  u8 i, n;
  for (i = 0; i < 8; i++) {
    OLED_WR_Byte(0xb0 + i, OLED_CMD);
    OLED_WR_Byte(0x02, OLED_CMD);
    OLED_WR_Byte(0x10, OLED_CMD);
    for (n = 0; n < 128; n++) OLED_WR_Byte(0, OLED_DATA);
  }
}

// 在指定位置显示一个字符（sizey: 8 或 16）
void OLED_ShowChar(u8 x, u8 y, u8 chr, u8 sizey) {
  u8 c = 0, sizex = sizey / 2, temp;
  u16 i = 0, size1;
  if (sizey == 8) size1 = 6;
  else size1 = (sizey / 8 + ((sizey % 8) ? 1 : 0)) * (sizey / 2);
  c = chr - ' ';  // 偏移到字库索引
  OLED_Set_Pos(x, y);
  for (i = 0; i < size1; i++) {
    if (i % sizex == 0 && sizey != 8) OLED_Set_Pos(x, y++);
    if (sizey == 8) {
      temp = pgm_read_byte(&asc2_0806[c][i]);
      OLED_WR_Byte(temp, OLED_DATA);
    } else if (sizey == 16) {
      temp = pgm_read_byte(&asc2_1608[c][i]);
      OLED_WR_Byte(temp, OLED_DATA);
    } else return;
  }
}

// m^n 幂函数
u32 oled_pow(u8 m, u8 n) {
  u32 result = 1;
  while (n--) result *= m;
  return result;
}

// 显示数字（len 位，sizey 字号）
void OLED_ShowNum(u8 x, u8 y, u32 num, u8 len, u8 sizey) {
  u8 t, temp, m = 0;
  u8 enshow = 0;
  if (sizey == 8) m = 2;
  for (t = 0; t < len; t++) {
    temp = (num / oled_pow(10, len - t - 1)) % 10;
    if (enshow == 0 && t < (len - 1)) {
      if (temp == 0) {
        OLED_ShowChar(x + (sizey / 2 + m) * t, y, ' ', sizey);
        continue;
      } else enshow = 1;
    }
    OLED_ShowChar(x + (sizey / 2 + m) * t, y, temp + '0', sizey);
  }
}

// 显示字符串
void OLED_ShowString(u8 x, u8 y, const char *chr, u8 sizey) {
  u8 j = 0;
  while (chr[j] != '\0') {
    OLED_ShowChar(x, y, chr[j++], sizey);
    if (sizey == 8) x += 6;
    else x += sizey / 2;
  }
}

// OLED 初始化
void OLED_Init(void) {
  pinMode(OLED_RES, OUTPUT);  // RES（I2C 版本未连接，仅占位）

  OLED_RES_Clr();
  delay(200);
  OLED_RES_Set();

  OLED_WR_Byte(0xAE, OLED_CMD); /* display off */
  OLED_WR_Byte(0x02, OLED_CMD); /* set lower column address */
  OLED_WR_Byte(0x10, OLED_CMD); /* set higher column address */
  OLED_WR_Byte(0x40, OLED_CMD); /* set display start line */
  OLED_WR_Byte(0xB0, OLED_CMD); /* set page address */
  OLED_WR_Byte(0x81, OLED_CMD); /* contract control */
  OLED_WR_Byte(0xcf, OLED_CMD); /* 128 */
  OLED_WR_Byte(0xA1, OLED_CMD); /* set segment remap */
  OLED_WR_Byte(0xA6, OLED_CMD); /* normal / reverse */
  OLED_WR_Byte(0xA8, OLED_CMD); /* multiplex ratio */
  OLED_WR_Byte(0x3F, OLED_CMD); /* duty = 1/64 */
  OLED_WR_Byte(0xad, OLED_CMD); /* set charge pump enable */
  OLED_WR_Byte(0x8b, OLED_CMD); /* 0x8B 内供 VCC */
  OLED_WR_Byte(0x33, OLED_CMD); /* 0X30---0X33 set VPP 9V */
  OLED_WR_Byte(0xC8, OLED_CMD); /* Com scan direction */
  OLED_WR_Byte(0xD3, OLED_CMD); /* set display offset */
  OLED_WR_Byte(0x00, OLED_CMD); /* 0x20 */
  OLED_WR_Byte(0xD5, OLED_CMD); /* set osc division */
  OLED_WR_Byte(0x80, OLED_CMD);
  OLED_WR_Byte(0xD9, OLED_CMD); /* set pre-charge period */
  OLED_WR_Byte(0x1f, OLED_CMD); /* 0x22 */
  OLED_WR_Byte(0xDA, OLED_CMD); /* set COM pins */
  OLED_WR_Byte(0x12, OLED_CMD);
  OLED_WR_Byte(0xdb, OLED_CMD); /* set vcomh */
  OLED_WR_Byte(0x40, OLED_CMD);
  OLED_Clear();
  OLED_WR_Byte(0xAF, OLED_CMD); /* display ON */
}

// ==================== 工具函数 ====================

unsigned long long getTimestamp() {
  return (unsigned long long)millis();
}

// ==================== AES-GCM 加解密 ====================

#define MAX_PT_LEN 320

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
  doc["iv"] = bytesToHex(iv, 12);
  doc["authTag"] = bytesToHex(tag, 16);
  String result;
  serializeJson(doc, result);
  return result;
}

String aesDecrypt(const char* jsonStr) {
  if (!aesKeyFromProvisioning) return "";
  StaticJsonDocument<768> doc;
  DeserializationError err = deserializeJson(doc, jsonStr);
  if (err) return "";
  const char* ctHex = doc["ciphertext"];
  const char* ivHex = doc["iv"];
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
  if (ret != 0) { Serial.printf("[AES] 解密失败: %d\n", ret); return ""; }
  plaintext[ctLen] = '\0';
  return String((char*)plaintext);
}