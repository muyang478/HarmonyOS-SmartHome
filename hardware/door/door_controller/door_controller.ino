/**
 * 智能门锁控制器 - ESP32 固件 (舵机控制, BLE 配网, 安全传输版)
 * ============================================
 * 硬件平台:   ESP32 Dev Module
 * 执行器:     SG90 舵机 (GPIO 13)

 * 安全通信:   MQTTS (TLS 1.2, 端口 8883) + AES-256-GCM 数据加密
 * 设备 ID:    由 APP 通过 BLE 配网下发，格式 door_{MAC后四位}（如 door_a3f1）
 * 功能:       舵机驱动门锁开/关, 状态反馈, LWT 在线监控
 * 认证方式:   烧录 CA 根证书实现单向 TLS 认证 (验证 Broker 身份)
 * ============================================
 *

 *   1. 开机检测 NVS 中是否已保存配网信息
 *   2. 未配网 → 启动 BLE 广播 "SmartHome_Door_XXXX"，等待 APP 下发凭证
 *   3. APP 通过特征值 0xFF02 写入 {ssid,pwd,token,aes_key,gateway_ip,device_id}
 *   4. ESP32 连接 WiFi → 存储凭证到 NVS → 通过 0xFF03 通知 APP 结果
 *   5. 已配网 → 直接从 NVS 加载凭证，跳过 BLE，连接 WiFi + MQTTS
 *
 * 依赖库 (Arduino Library Manager):
 *   - PubSubClient        by Nick O'Leary    (MQTT 客户端)
 *   - ESP32Servo          by Kevin Harrington (舵机控制)
 *   - ArduinoJson         by Benoit Blanchon (JSON 解析与构建, v6.x)
 *   - ESP32 BLE Arduino   (ESP32 核心自带)
 *   - Preferences         (ESP32 核心自带, NVS 存储)
 *
 * 硬件接线:
 *   - SG90 信号线 → GPIO 13
 *   - SG90 电源线 → 5V / VIN
 *   - SG90 地线   → GND
 *
 * 烧录前修改:
 *   - 首次烧录无需修改任何配置，WiFi/密钥/gateway_ip 均通过 BLE 配网动态下发
 *   - DEVICE_ID 由 APP 通过 BLE 配网下发，格式为 door_{MAC后四位}
 *   - CA 根证书在 common/certs.h 中统一维护
 */

// ── 固件体积优化 ──
#define MQTT_MAX_PACKET_SIZE 768
#define ARDUINOJSON_ENABLE_STD_STRING 0
#define ARDUINOJSON_ENABLE_ARDUINO_STRING 1

#include <WiFi.h>
#include <WiFiClientSecure.h>
#include <PubSubClient.h>
#include <ESP32Servo.h>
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
const char* DEFAULT_DEVICE_ID = "door_fallback";

// MQTT Broker 端口（固定值，生产环境使用 MQTTS 8883）
const uint16_t MQTT_PORT = 8883;

// 舵机引脚与角度配置
const int SERVO_PIN     = 13;
const int ANGLE_OPEN    = 90;
const int ANGLE_CLOSE   = 0;

// ---- 安全配置（CA 证书，由共享头文件提供） ----
// AES 密钥将通过 BLE 配网动态下发并存储于 NVS，不再硬编码
#include "../../common/certs.h"

// ==================== 运行时配置（从 NVS 加载或 BLE 配网下发） ====================

String wifiSSID      = "";
String wifiPassword  = "";
String aesKeyBase64  = "";
String gatewayIP     = "";
String deviceId      = DEFAULT_DEVICE_ID;

// AES 密钥缓冲区（32 字节，从 Base64 解码而来）
uint8_t aesKeyDynamic[32];
bool    aesKeyFromProvisioning = false;

// 配网状态
bool    provisioned = false;

// 异步配网状态机（避免在 BLE 回调中阻塞等待 WiFi）
bool    pendingWiFiConnect = false;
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
String             bleStatusMessage   = "";

// ==================== MQTT Topic ====================

String topic_cmd;
String topic_state;
String topic_status;

// ==================== 全局对象 ====================

WiFiClientSecure    wifiClient;
PubSubClient      mqttClient(wifiClient);
Servo             doorServo;

// 当前门状态
String currentStatus  = "close";
int    currentAngle   = ANGLE_CLOSE;
bool   doorOnline     = false;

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
void setDoor(const String& targetStatus, int targetAngle);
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

bool loadFromNVS() {
  Preferences prefs;
  if (!prefs.begin(NVS_NS, true)) {
    Serial.println("[NVS] 无法打开 NVS 命名空间（只读）");
    return false;
  }

  String ssid  = prefs.getString(NVS_KEY_SSID, "");
  String pwd   = prefs.getString(NVS_KEY_PWD, "");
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

uint8_t* getEffectiveAesKey() {
  return aesKeyFromProvisioning ? aesKeyDynamic : nullptr;
}

// ==================== BLE 回调类 ====================

class ProvisionWriteCallback : public BLECharacteristicCallbacks {
  void onWrite(BLECharacteristic* pCharacteristic) override {
    String value = pCharacteristic->getValue().c_str();
    Serial.println("[BLE] 正在处理配网参数");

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

    if (strlen(ssid) == 0 || strlen(pwd) == 0 || strlen(aesKeyB64) == 0 || strlen(gwIP) == 0) {

      bleStatusMessage = "{\"code\":400,\"msg\":\"Missing required fields\"}";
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

    wifiSSID      = String(ssid);
    wifiPassword  = String(pwd);
    aesKeyBase64  = String(aesKeyB64);
    gatewayIP     = String(gwIP);

    if (strlen(devId) > 0) {
      String nextId = String(devId);
      if (nextId != deviceId) {

        deviceId = nextId;
      }
    }



    if (pCharNotify) {
      String ack = "{\"code\":202,\"msg\":\"Credentials received, connecting WiFi...\"}";
      pCharNotify->setValue(ack.c_str());
      pCharNotify->notify();
      Serial.println("[BLE] → 0xFF03 Notify (ACK): 凭证已接收，异步连接 WiFi");
      delay(500);
    }

    if (pBLEServer) {
      pBLEServer->getAdvertising()->stop();
      Serial.println("[BLE] 广播已停止，准备释放射频资源");
    }
    delay(100);

    pendingSSID = wifiSSID;
    pendingPWD  = wifiPassword;
    pendingAES  = aesKeyBase64;
    pendingGW   = gatewayIP;
    pendingWiFiConnect = true;

    delay(200);
  }
};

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
 * 广播名: SmartHome_Door_XXXX (XXXX = chipId 后 4 位)
 */
void startBLEProvisioning() {
  String bleName = getBLEDeviceName();


  BLEDevice::init(bleName.c_str());

  pBLEServer = BLEDevice::createServer();
  pBLEServer->setCallbacks(new ProvisionServerCallback());

  BLEService* pService = pBLEServer->createService(BLE_SERVICE_UUID);

  pCharWrite = pService->createCharacteristic(
    BLE_CHAR_WRITE_UUID,
    BLECharacteristic::PROPERTY_WRITE
  );
  pCharWrite->setCallbacks(new ProvisionWriteCallback());

  pCharNotify = pService->createCharacteristic(
    BLE_CHAR_NOTIFY_UUID,
    BLECharacteristic::PROPERTY_NOTIFY
  );
  pCharNotify->addDescriptor(new BLE2902());

  pService->start();

  BLEAdvertising* pAdvertising = BLEDevice::getAdvertising();
  pAdvertising->addServiceUUID(BLE_SERVICE_UUID);
  pAdvertising->setScanResponse(true);
  pAdvertising->setMinPreferred(0x06);
  pAdvertising->setMaxPreferred(0x12);
  BLEDevice::startAdvertising();

  Serial.println("[BLE] 广播已启动, 等待 APP 连接...");
}

/**
 * 获取 BLE 广播名: SmartHome_Door_XXXX
 * XXXX = chipId 后 4 位大写十六进制
 */
String getBLEDeviceName() {
  uint64_t chipId = ESP.getEfuseMac();
  uint16_t shortId = (uint16_t)(chipId & 0xFFFF);
  char suffix[5];
  sprintf(suffix, "%04X", shortId);
  return "SmartHome_Door_" + String(suffix);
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
  Serial.println("  智能门锁控制器 - ESP32 (BLE配网+安全传输版)");
  Serial.println("============================================");

  // 初始化舵机
  doorServo.attach(SERVO_PIN);
  doorServo.write(ANGLE_CLOSE);
  Serial.printf("[硬件] 舵机已初始化, 引脚 GPIO%d, 初始角度 %d°\n", SERVO_PIN, ANGLE_CLOSE);

  // BOOT 按键初始化（GPIO0，上拉，按下为 LOW）
  pinMode(BOOT_BUTTON_PIN, INPUT_PULLUP);

  // ── 步骤 0: 上电 5 秒内长按 BOOT 键 ≥ 3 秒 → 清除 NVS 配网记录 ──
  logProvisioningStatus("SmartHome Door", "Hold BOOT 3s to reset");

  bool bootPressed = false;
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

  if (bootPressed) {
    unsigned long held = millis() - pressStart;
    if (held >= BOOT_LONG_PRESS_MS) {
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


    topic_cmd    = "smarthome/device/" + deviceId + "/cmd";
    topic_state  = "smarthome/device/" + deviceId + "/state";
    topic_status = "smarthome/device/" + deviceId + "/status";

    connectWiFiProvisioned();

    if (!aesKeyFromProvisioning) {
      Serial.println("[AES] ⚠️ 配网密钥无效，AES 加解密将不可用！请重新 BLE 配网。");
    }

    wifiClient.setCACert(CA_CERT);

    mqttClient.setBufferSize(768);
    mqttClient.setServer(gatewayIP.c_str(), MQTT_PORT);
    mqttClient.setCallback(mqttCallback);
    mqttClient.setKeepAlive(30);

    connectMQTT();

  } else {
    // ===== 未配网：启动 BLE 配网模式 =====
    Serial.println("[配网] 未找到配网记录，进入 BLE 配网模式");
    logProvisioningStatus("BLE Config", getBLEDeviceName());

    topic_cmd    = "smarthome/device/" + deviceId + "/cmd";
    topic_state  = "smarthome/device/" + deviceId + "/state";
    topic_status = "smarthome/device/" + deviceId + "/status";

    startBLEProvisioning();

    unsigned long bleStartTime = millis();
    while (!bleProvisionDone) {
      if (pendingWiFiConnect) {
        pendingWiFiConnect = false;

        logProvisioningStatus("Connecting...", String("WiFi: ") + pendingSSID);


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


          saveToNVS(pendingSSID, pendingPWD, pendingAES, pendingGW);
          logProvisioningStatus("WiFi OK!", localIP);

          BLEDevice::deinit(false);
          Serial.println("[BLE] BLE 栈已释放，WiFi 独占射频");

          delay(1000);

          bleProvisionDone = true;
          provisioned = true;
          break;
        } else {
          Serial.println("\n[WiFi] BLE 配网 WiFi 连接失败");
          logProvisioningStatus("WiFi Failed!", "");
          if (pBLEServer) {
            pBLEServer->startAdvertising();
          }
        }
      }

      delay(100);

      if (millis() - bleStartTime > 300000) {
        Serial.println("[BLE] 配网超时，重启设备...");
        delay(1000);
        ESP.restart();
      }
    }

    topic_cmd    = "smarthome/device/" + deviceId + "/cmd";
    topic_state  = "smarthome/device/" + deviceId + "/state";
    topic_status = "smarthome/device/" + deviceId + "/status";

    Serial.println("[配网] BLE 配网完成，继续初始化 MQTTS 连接...");



    wifiClient.setCACert(CA_CERT);

    mqttClient.setBufferSize(768);
    mqttClient.setServer(gatewayIP.c_str(), MQTT_PORT);
    mqttClient.setCallback(mqttCallback);
    mqttClient.setKeepAlive(30);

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
      pendingWiFiConnect = false;
      bleDeviceConnected = false;
      bleProvisionDone = false;
      provisioned = false;
      pBLEServer->startAdvertising();
      return;
    }

    Serial.println("\n[WiFi] 连接成功!");
    String localIP = WiFi.localIP().toString();


    saveToNVS(pendingSSID, pendingPWD, pendingAES, pendingGW);
    logProvisioningStatus("WiFi OK!", localIP);

    BLEDevice::deinit(false);
    Serial.println("[BLE] BLE 栈已释放，WiFi 独占射频");

    delay(1000);

    bleProvisionDone = true;
    provisioned = true;
    return;
  }

  // ---- BLE 配网完成后的 MQTT 初始化（仅执行一次） ----
  if (provisioned && !doorOnline) {
    topic_cmd    = "smarthome/device/" + deviceId + "/cmd";
    topic_state  = "smarthome/device/" + deviceId + "/state";
    topic_status = "smarthome/device/" + deviceId + "/status";

    Serial.println("[配网] BLE 配网完成，初始化 MQTTS 连接...");



    wifiClient.setCACert(CA_CERT);

    mqttClient.setBufferSize(768);
    mqttClient.setServer(gatewayIP.c_str(), MQTT_PORT);
    mqttClient.setCallback(mqttCallback);
    mqttClient.setKeepAlive(30);

    connectMQTT();
  }

  // ---- 正常运行：MQTT 保持连接 ----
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

      mqttClient.subscribe(topic_cmd.c_str(), 1);


      publishStatus("online");

      doorOnline = true;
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

  char buffer[1024];
  unsigned int copyLen = length < sizeof(buffer) - 1 ? length : sizeof(buffer) - 1;
  memcpy(buffer, payload, copyLen);
  buffer[copyLen] = '\0';

  Serial.printf("[MQTTS] ← 收到消息 (%u 字节)\n", length);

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

// ==================== 指令处理 ====================

void handleCommand(const String& msgId, const String& action, JsonObject params) {
  if (action == "set_door") {
    const char* targetStatus = params["status"] | "";
    int targetAngle = params["angle"] | -1;

    if (strlen(targetStatus) == 0 && targetAngle < 0) {
      publishState(msgId, 400, "缺少 status 或 angle 参数");
      return;
    }

    if (strlen(targetStatus) > 0 && targetAngle < 0) {
      if (strcmp(targetStatus, "open") == 0) {
        targetAngle = ANGLE_OPEN;
      } else if (strcmp(targetStatus, "close") == 0) {
        targetAngle = ANGLE_CLOSE;
      } else {
        publishState(msgId, 400, "status 值必须为 'open' 或 'close'");
        return;
      }
    }

    if (strlen(targetStatus) == 0 && targetAngle >= 0) {
      targetStatus = (targetAngle >= (ANGLE_OPEN / 2)) ? "open" : "close";
    }

    if (targetAngle < 0 || targetAngle > 180) {
      publishState(msgId, 400, "angle 必须在 0~180 范围内");
      return;
    }

    setDoor(targetStatus, targetAngle);
    publishState(msgId, 200, "success");
  } else {
    publishState(msgId, 400, "未知的 action: " + action);
  }
}

// ==================== 舵机控制 ====================

void setDoor(const String& targetStatus, int targetAngle) {


  doorServo.write(targetAngle);
  delay(500);

  currentStatus = targetStatus;
  currentAngle  = targetAngle;


}

// ==================== 状态上报 ====================

void publishState(const String& replyToMsgId, int code, const String& msg) {
  StaticJsonDocument<256> doc;
  doc["reply_to_msg_id"] = replyToMsgId;
  doc["code"]    = code;
  doc["msg"]     = msg;
  doc["timestamp"] = getTimestamp();

  JsonObject stateObj = doc.createNestedObject("state");
  stateObj["status"] = currentStatus;
  stateObj["angle"]  = currentAngle;

  String payload;
  serializeJson(doc, payload);

  String encrypted = aesEncrypt(payload);
  if (encrypted.length() > 0) {
    bool retained = (replyToMsgId.length() == 0);
    mqttClient.publish(topic_state.c_str(), encrypted.c_str(), retained);

  } else {
    Serial.println("[AES] 状态加密失败，已取消发送");
  }
}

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

  uint8_t* key = getEffectiveAesKey();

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

  uint8_t* key = getEffectiveAesKey();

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
