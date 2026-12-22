/**
 * IoTDA Cloud Gateway Bridge Module
 * ==================================
 *
 * 职责：Bridge Server 作为华为云 IoTDA 的网关设备，通过 MQTTS 协议连接 IoTDA 平台，
 * 实现以下功能：
 *   1. 子设备拓扑管理（注册 / 删除子设备拓扑）
 *   2. 云端命令转发（IoTDA 下发命令 → 转发到 ESP32 → 回传执行结果）
 *   3. 状态镜像上报（ESP32 状态 → 转换字段 → 上报 IoTDA 属性 / 在线状态）
 *
 * 安全认证：
 *   - MQTTS (TLS 1.2, 端口 8883) 传输层加密
 *   - HMAC-SHA256 设备认证（password = HMAC-SHA256(sha256(secret), timestamp)）
 *   - CA 根证书验证（DigiCert Baltimore CyberTrust Root）
 *
 * 参考规范：

 */

const crypto = require('crypto');
const mqtt = require('mqtt');
const fs = require('fs');

// ============================================================================
// DigiCert Baltimore CyberTrust Root CA (华为云 IoTDA MQTTS 使用)
// 公开证书，作为 CA 文件缺失时的兜底方案
// ============================================================================
const BALTIMORE_ROOT_CA_PEM = `-----BEGIN CERTIFICATE-----
MIIDdzCCAl+gAwIBAgIEAgAAuTANBgkqhkiG9w0BAQUFADBaMQswCQYDVQQGEwJJ
RTESMBAGA1UEChMJQmFsdGltb3JlMRMwEQYDVQQLEwpDeWJlclRydXN0MSIwIAYD
VQQDExlCYWx0aW1vcmUgQ3liZXJUcnVzdCBSb290MB4XDTAwMDUxMjE4NDYwMFoX
DTI1MDUxMjIzNTkwMFowWjELMAkGA1UEBhMCSUUxEjAQBgNVBAoTCUJhbHRpbW9y
ZTETMBEGA1UECxMKQ3liZXJUcnVzdDEiMCAGA1UEAxMZQmFsdGltb3JlIEN5YmVy
VHJ1c3QgUm9vdDCCASIwDQYJKoZIhvcNAQEBBQADggEPADCCAQoCggEBAKMEuyKr
mD1X6CZymrV51Cni4eiVgLGw41uOKymaZN+hXe2wCQVt2yguzmKiYv60iNoS6zjr
IZ3AQSsBUnuId9Mcj8e6uYi1agnnc+gRQKfRzMpijS3ljwumUNKoUMMo6vWrJYeK
mpYcqWe4PwzV9/lSEy/CG9VwcPCPwBLKBsua4dnKM3p31vjsufFoREJIE9LAwqSu
XmD+tqYF/LTdB1kC1FkYmGP1pWPgkAx9XbIGevOF6uvUA65ehD5f/xXtabz5OTZy
dc93Uk3zyZAsuT3lySNTPx8kmCFcB5kpvcY67Oduhjprl3RjM71oGDHweI12v/ye
jl0qhqdNkNwnGjkCAwEAAaNFMEMwHQYDVR0OBBYEFOWdWTCCR1jMrPoIVDaGezq1
BE3wMBIGA1UdEwEB/wQIMAYBAf8CAQMwDgYDVR0PAQH/BAQDAgEGMA0GCSqGSIb3
DQEBBQUAA4IBAQCFDF2O5G9RaEIFoNahiTy0BdomUEEJaj5PJyEBsDmzkMIcMTeh
e4gBIQJfuHF5GwwRqFxO8k8JLcmS4ZJYhj1AYgbgEhgg9qGgKjgF5AUtEYmjLL+M
pO7A2oMEbLBQ3UqaG6L3SYcqE6Gv8dNqI9+SoGQ0AnUB8hjq4E7bxX5lZnGZVHSY
qoM8ZtrTtDxWyVJRHHAG2v4bVq3QLZpMr+MoTW5y/L+kEJn0ZGHh2MfOgHN0ZX8T
0JRLdQvIKsBYqVwXMRjHq5aA3AcdJTkYpRCKvEfKDiQFQhAEHUO+dOQQnE5BcVzY
GJfSsBLzsyCmtB+B4MKq6/zyE4KNZfLACuqz
-----END CERTIFICATE-----`;

// ============================================================================
// 映射表
// ============================================================================

/** deviceType → IoTDA product_id（子设备拓扑注册使用） */
const DEVICE_TYPE_TO_PRODUCT = {
  light: process.env.IOTDA_PRODUCT_LIGHT || '',
  door: process.env.IOTDA_PRODUCT_DOOR || '',
  air_conditioner: process.env.IOTDA_PRODUCT_AIR_CONDITIONER || '',
  temp_humidity: process.env.IOTDA_PRODUCT_TEMP_HUMIDITY || '',
};

/** deviceType → IoTDA service_id（属性上报使用，与 IoTDA 控制台产品模型定义一致） */
const DEVICE_TYPE_TO_SERVICE = {
  light:            '灯的开关',
  door:             '门锁开关',
  air_conditioner:  '空调调节',
  temp_humidity:    '温湿度传感器',
};

// ============================================================================
// 工具函数
// ============================================================================

function getUtcTimestamp() {
  const now = new Date();
  const Y = now.getUTCFullYear().toString();
  const M = String(now.getUTCMonth() + 1).padStart(2, '0');
  const D = String(now.getUTCDate()).padStart(2, '0');
  const h = String(now.getUTCHours()).padStart(2, '0');
  return `${Y}${M}${D}${h}`;
}

/**
 * 华为云 IoTDA event_time 格式：YYYYMMDDTHHMMSSZ（无连字符）
 * 例: 20260731T064621Z
 */
function getIotdaEventTime() {
  const now = new Date();
  const Y = now.getUTCFullYear().toString();
  const M = String(now.getUTCMonth() + 1).padStart(2, '0');
  const D = String(now.getUTCDate()).padStart(2, '0');
  const h = String(now.getUTCHours()).padStart(2, '0');
  const m = String(now.getUTCMinutes()).padStart(2, '0');
  const s = String(now.getUTCSeconds()).padStart(2, '0');
  return `${Y}${M}${D}T${h}${m}${s}Z`;
}

/**
 * HMAC-SHA256 密码计算
 * 华为云 IoTDA 公式: password = HMAC-SHA256(key=timestamp, data=deviceSecret)
 * timestamp 格式: YYYYMMDDHH（到小时）
 */
function computeIotdaPassword(secret, timestamp) {
  return crypto.createHmac('sha256', timestamp).update(secret, 'utf8').digest('hex');
}

function computeIotdaClientId(gwDeviceId, timestamp) {
  return `${gwDeviceId}_0_0_${timestamp}`;
}

function loadCaCert(caCertPath) {
  try {
    if (caCertPath && fs.existsSync(caCertPath)) {
      return fs.readFileSync(caCertPath);
    }
  } catch (e) { /* fall through */ }
  console.warn('[IoTDA] CA 证书文件未找到，使用内置 Baltimore Root CA 兜底');
  return BALTIMORE_ROOT_CA_PEM;
}

// ============================================================================
// 工厂函数
// ============================================================================

function createIotdaGateway(options) {
  const {
    deviceCache,
    deviceKeys,
    deletedDevices,
    aesEncrypt,
    aesDecrypt,
    stateSnakeToCamel,
    paramsCamelToSnake,
    inferDeviceType,
    localMqttPublish,
  } = options;

  // ---- 配置 ----
  const projectId = process.env.IOTDA_PROJECT_ID || '';
  const rawGwDeviceId = process.env.IOTDA_GW_DEVICE_ID || 'example_gateway';
  const gwDeviceId = projectId ? `${projectId}_${rawGwDeviceId}` : rawGwDeviceId;
  const gwSecret = process.env.IOTDA_GW_SECRET || '';
  const endpoint = process.env.IOTDA_ENDPOINT || '';
  const cmdTimeout = parseInt(process.env.IOTDA_CMD_TIMEOUT, 10) || 5000;
  const caCertPath = process.env.IOTDA_CA_CERT || '';

  // IoTDA 要求 username/clientId/topic 格式为 {projectId}_{deviceId}
  const iotdaDeviceId = projectId ? `${projectId}_${gwDeviceId}` : gwDeviceId;

  // ---- 内部状态 ----
  let iotdaClient = null;
  let connected = false;
  const iotdaPendingCommands = new Map();
  // 待注册/删除的设备队列（IoTDA 断连时缓存，重连后批量重试）
  const pendingTopologyOps = [];

  // ---- 日志 ----
  const log = {
    info: (...args) => console.log('[IoTDA]', ...args),
    warn: (...args) => console.warn('[IoTDA]', ...args),
    error: (...args) => console.error('[IoTDA]', ...args),
  };

  // ---- 内部工具 ----

  /**
   * 将 deviceId 映射为 IoTDA product_id
   */
  function getProductId(deviceId) {
    const deviceType = inferDeviceType(deviceId);
    return DEVICE_TYPE_TO_PRODUCT[deviceType] || null;
  }

  /**
   * 将 deviceId 映射为 IoTDA service_id
   */
  function getServiceId(deviceId) {
    const deviceType = inferDeviceType(deviceId);
    return DEVICE_TYPE_TO_SERVICE[deviceType] || null;
  }

  /**
   * 安全发布消息到 IoTDA（仅在已连接时发布）
   */
  function publishToIotda(topic, payload, opts = { qos: 1, retain: false }) {
    if (!iotdaClient || !connected) {
      log.warn('IoTDA 未连接，丢弃发布');
      return false;
    }
    const msg = typeof payload === 'object' ? JSON.stringify(payload) : payload;
    iotdaClient.publish(topic, msg, opts, (err) => {
      if (err) log.error('发布失败');
    });
    return true;
  }

  // =========================================================================
  // 子设备拓扑管理
  // =========================================================================

  /**
   * 批量注册所有已存子设备拓扑到 IoTDA
   */
  function batchRegisterDevices() {
    const devices = [];
    for (const [deviceId] of deviceCache) {
      if (deletedDevices.has(deviceId)) continue;
      const productId = getProductId(deviceId);
      if (!productId) {
        log.warn('跳过拓扑注册');
        continue;
      }
      devices.push({
        device_id: deviceId,
        name: deviceId,
        product_id: productId,
        description: `ESP32 ${inferDeviceType(deviceId)} device`,
      });
    }

    if (devices.length === 0) {
      log.info('无子设备需要批量注册');
      return;
    }

    log.info('批量注册');
    publishToIotda(
      `$oc/devices/${gwDeviceId}/sys/gateway/sub_devices/register`,
      { devices }
    );
  }

  /**
   * IoTDA 重连后重放所有设备当前状态，恢复云端影子。
   */
  function replayDeviceStates() {
    const statuses = [];
    for (const [deviceId, cached] of deviceCache) {
      if (deletedDevices.has(deviceId)) continue;

      // 收集子设备在线状态
      statuses.push({
        device_id: deviceId,
        status: cached.online ? 'ONLINE' : 'OFFLINE',
      });

      // 重放属性状态（网关代子设备批量格式）
      const report = buildPropertyReport(deviceId, cached.state);
      if (report) {
        publishToIotda(getPropertyReportTopic(), report);
      }
    }

    // 子设备状态批量上报到网关级 topic
    if (statuses.length > 0) {
      publishToIotda(
        `$oc/devices/${gwDeviceId}/sys/gateway/sub_devices/status`,
        { device_statuses: statuses }
      );
      log.info('已重放');
    }
  }

  // =========================================================================
  // 命令处理（IoTDA → ESP32）
  // =========================================================================

  /**
   * 从 topic 中提取 request_id
   */
  function extractRequestId(topic) {
    const match = topic.match(/request_id=([^/]+)$/);
    return match ? match[1] : null;
  }

  /**
   * 处理 IoTDA 下发的事件（子设备拓扑注册/删除响应等）
   */
  function handlePlatformEvent(topic, payload) {
    const raw = typeof payload === 'string' ? payload : payload.toString();
    log.info('[IoTDA] 收到平台消息');

    let event;
    try {
      event = JSON.parse(raw);
    } catch (e) {
      log.error('[IoTDA] 事件 payload 解析失败');
      return;
    }

    // 子设备拓扑管理事件（events/down 或 gateway 响应）
    if (event.object_device_id && event.services) {
      for (const svc of event.services) {
        const eventType = svc.event_type;
        if (eventType === 'sub_device_add_response' || eventType === 'sub_device_add_notify'
            || eventType === 'sub_device_delete_response' || eventType === 'sub_device_delete_notify') {
          const result = svc.paras || {};
          const succeeded = result.successful_devices || [];
          const failed = result.failed_devices || [];
          for (const dev of succeeded) {
            log.info('[IoTDA] 子设备拓扑注册成功');
          }
          for (const dev of failed) {
            log.warn('[IoTDA] 子设备拓扑注册失败');
          }
        }
      }
    }

    // 拓扑注册/删除直接响应（sys/gateway/sub_devices/register/response）
    if (event.devices && Array.isArray(event.devices)) {
      for (const dev of event.devices) {
        if (dev.status_code !== undefined && dev.status_code !== 200) {
          log.warn('设备拓扑更新失败');
        } else {
          log.info('设备拓扑已更新');
        }
      }
    }

    // 通用事件/错误响应
    if (event.result_code !== undefined) {
      log.info('[IoTDA] 收到事件响应');
    }
  }

  /**
   * 处理 IoTDA 下发的设备命令
   */
  function handleCloudCommand(topic, payload) {
    const requestId = extractRequestId(topic);
    if (!requestId) {
      log.warn('无法从 topic 提取 request_id');
      return;
    }

    let cmd;
    try {
      cmd = JSON.parse(payload.toString());
    } catch (e) {
      log.error('命令 payload 解析失败');
      return;
    }

    const { object_device_id: targetDeviceId, command_name: commandName,
            service_id: serviceId, paras = {} } = cmd;

    if (!targetDeviceId || !commandName) {
      log.warn('命令缺少 object_device_id 或 command_name');
      respondCommandError(requestId, commandName || 'unknown',
        'missing object_device_id or command_name');
      return;
    }

    // 检查目标设备是否已注册
    if (!deviceCache.has(targetDeviceId)) {
      log.warn('目标设备未注册');
      respondCommandError(requestId, commandName, 'device not registered');
      return;
    }

    // camelCase → snake_case 字段转换
    const snakeParams = paramsCamelToSnake(commandName, paras);

    // 生成本地 msg_id（iotda_ 前缀与 HTTP 的 gw_ 前缀区分）
    const msgId = `iotda_${Date.now()}_${Math.random().toString(36).substr(2, 6)}`;
    const cmdPayload = { msg_id: msgId, action: commandName, params: snakeParams };

    // AES-GCM 加密
    let encryptedPayload;
    try {
      encryptedPayload = aesEncrypt(cmdPayload, targetDeviceId);
    } catch (e) {
      log.error('设备指令加密失败');
      respondCommandError(requestId, commandName, 'encryption error');
      return;
    }

    // 发布到本地 MQTT
    const topicLocal = `smarthome/device/${targetDeviceId}/cmd`;
    localMqttPublish(topicLocal, JSON.stringify(encryptedPayload), { qos: 1, retain: false });
    log.info('云端命令转发');

    // 等待 ESP32 ACK，超时后回传 IoTDA 失败
    const timer = setTimeout(() => {
      iotdaPendingCommands.delete(msgId);
      log.warn('云端命令超时');
      respondCommandError(requestId, commandName, 'device response timeout');
    }, cmdTimeout);

    // 缓存命令参数：ACK 成功时将配置值（如 reportInterval）写入设备缓存，
    // 弥补部分固件版本不回报配置字段的问题，确保云端影子反映真实配置。
    iotdaPendingCommands.set(msgId, { requestId, commandName, timer, paras, targetDeviceId });
  }

  /**
   * 回传 IoTDA 命令成功响应
   */
  function respondCommandOk(requestId, commandName) {
    publishToIotda(
      `$oc/devices/${gwDeviceId}/sys/commands/response/request_id=${requestId}`,
      { result_code: 0, response_name: commandName, paras: { result: 'success' } }
    );
  }

  /**
   * 回传 IoTDA 命令失败响应
   */
  function respondCommandError(requestId, commandName, errorDetail) {
    publishToIotda(
      `$oc/devices/${gwDeviceId}/sys/commands/response/request_id=${requestId}`,
      {
        result_code: 1,
        response_name: commandName,
        paras: { result: 'error', error_detail: errorDetail },
      }
    );
  }

  // =========================================================================
  // 属性/状态上报（ESP32 → IoTDA）
  // =========================================================================

  /**
   * 构建 IoTDA 属性上报 payload（网关代子设备批量上报格式）
   *
   * 重要：必须使用网关级 topic `$oc/devices/{gwDeviceId}/sys/gateway/sub_devices/properties/report`
   * 且 payload 用 `devices: [{ device_id, services }]` 指定目标子设备。
   * 若直接用 `$oc/devices/{子设备}/sys/properties/report`，IoTDA 会把属性归因到
   * MQTT 身份（网关设备）而非子设备，导致子设备影子永远为空。
   *
   * 实测验证（2026-07-31）：批量格式成功写入子设备影子，单设备格式只写进网关影子。
   */
  function buildPropertyReport(deviceId, camelState) {
    const serviceId = getServiceId(deviceId);
    if (!serviceId) return null;
    return {
      devices: [{
        device_id: deviceId,
        services: [{
          service_id: serviceId,
          properties: camelState,
          event_time: getIotdaEventTime(),
        }],
      }],
    };
  }

  /**
   * 网关代子设备属性上报的目标 topic
   */
  function getPropertyReportTopic() {
    return `$oc/devices/${gwDeviceId}/sys/gateway/sub_devices/properties/report`;
  }

  // =========================================================================
  // 公开 API（钩子函数，供 server.js 调用）
  // =========================================================================

  /** ESP32 ACK 处理：检查 reply_to_msg_id 是否匹配 IoTDA 待响应的命令 */
  function tryResolveCloudCommand(deviceId, rawData) {
    if (!rawData.reply_to_msg_id) return false;
    const entry = iotdaPendingCommands.get(rawData.reply_to_msg_id);
    if (!entry) return false;

    clearTimeout(entry.timer);
    iotdaPendingCommands.delete(rawData.reply_to_msg_id);

    if (rawData.code === 200) {
      // ACK 成功后，若命令带配置参数（如 set_temprh 的 reportInterval），
      // 写入设备缓存，确保影子反映真实配置（部分固件版本不回报配置字段）。
      if (entry.paras && typeof entry.paras === 'object') {
        const cached = deviceCache.get(entry.targetDeviceId);
        if (cached) {
          for (const [key, value] of Object.entries(entry.paras)) {
            if (key === 'reportInterval') {
              cached.state = Object.assign({}, cached.state, { reportInterval: value });
              log.info('[IoTDA] 命令 ACK 成功，缓存已更新');
            }
          }
        }
      }
      respondCommandOk(entry.requestId, entry.commandName);
    } else {
      respondCommandError(entry.requestId, entry.commandName,
        rawData.msg || 'device execution failed');
    }
    return true;
  }

  function onDeviceRegistered({ deviceId, deviceType }) {
    const productId = DEVICE_TYPE_TO_PRODUCT[deviceType];
    if (!productId) {
      log.warn('设备注册跳过 IoTDA 拓扑');
      return;
    }

    const payload = { devices: [{ device_id: deviceId, name: deviceId, product_id: productId,
                  description: `ESP32 ${deviceType} device` }] };
    const topic = `$oc/devices/${gwDeviceId}/sys/gateway/sub_devices/register`;

    if (!connected) {
      log.warn('IoTDA 未连接，设备注册请求已入队');
      pendingTopologyOps.push({ type: 'register', deviceId, productId, topic, payload });
      return;
    }
    log.info('注册子设备拓扑');
    publishToIotda(topic, payload);
  }

  function onDeviceDeleted(deviceId, deviceType) {
    const productId = DEVICE_TYPE_TO_PRODUCT[deviceType] || getProductId(deviceId);
    if (!productId) {
      log.warn('设备删除跳过 IoTDA 拓扑');
      return;
    }

    const payload = { devices: [{ device_id: deviceId, product_id: productId }] };
    const topic = `$oc/devices/${gwDeviceId}/sys/gateway/sub_devices/delete`;

    if (!connected) {
      log.warn('IoTDA 未连接，设备删除请求已入队');
      pendingTopologyOps.push({ type: 'delete', deviceId, productId, topic, payload });
      return;
    }
    log.info('删除子设备拓扑');
    publishToIotda(topic, payload);
  }

  function onStateMessage(deviceId, rawData, camelState) {
    // 优先检查 IoTDA 待响应命令（ACK 成功可能写入 reportInterval 到缓存）
    tryResolveCloudCommand(deviceId, rawData);

    // 上报属性到 IoTDA（网关代子设备批量格式，写影子到子设备）。
    // 使用最新缓存值，确保 ACK 刚写入的 reportInterval 也包含在内。
    const cached = deviceCache.get(deviceId);
    const stateForReport = (cached && cached.state) ? cached.state : camelState;
    const report = buildPropertyReport(deviceId, stateForReport);
    if (report) {
      publishToIotda(getPropertyReportTopic(), report);
    }
  }

  function onStatusMessage(deviceId, rawData, online) {
    // 子设备状态通过网关级 topic 批量上报
    publishToIotda(
      `$oc/devices/${gwDeviceId}/sys/gateway/sub_devices/status`,
      {
        device_statuses: [{
          device_id: deviceId,
          status: online ? 'ONLINE' : 'OFFLINE',
        }],
      }
    );
  }

  // =========================================================================
  // 连接管理
  // =========================================================================

  function connect() {
    return new Promise((resolve, reject) => {
      if (!endpoint) {
        const err = new Error('IOTDA_ENDPOINT 未配置');
        log.error('云端配置不完整');
        reject(err);
        return;
      }
      if (!gwSecret) {
        const err = new Error('IOTDA_GW_SECRET 未配置');
        log.error('云端配置不完整');
        reject(err);
        return;
      }

      const timestamp = getUtcTimestamp();
      const password = computeIotdaPassword(gwSecret, timestamp);
      const clientId = computeIotdaClientId(gwDeviceId, timestamp);
      const caCert = loadCaCert(caCertPath);

      log.info('正在连接 IoTDA');

      iotdaClient = mqtt.connect(`mqtts://${endpoint}:8883`, {
        clientId,
        username: gwDeviceId,
        password,
        ca: [typeof caCert === 'string' ? caCert : caCert.toString()],
        rejectUnauthorized: true,
        keepalive: 120,
        clean: false,
        reconnectPeriod: 10000,
        connectTimeout: 30000,
      });

      iotdaClient.on('connect', () => {
        connected = true;
        log.info('已连接 IoTDA MQTTS Broker');

        // 先订阅所有必需 topic，再执行批量操作（避免竞态条件导致丢失响应）
        const cmdTopic = `$oc/devices/${gwDeviceId}/sys/commands/#`;
        const eventTopic = `$oc/devices/${gwDeviceId}/sys/events/down`;
        // 拓扑注册/删除响应 topic（精确匹配，避免通配符订阅被拒）
        const registerRespTopic = `$oc/devices/${gwDeviceId}/sys/gateway/sub_devices/register/response`;
        const deleteRespTopic = `$oc/devices/${gwDeviceId}/sys/gateway/sub_devices/delete/response`;

        const subs = [
          { topic: cmdTopic, label: 'commands' },
          { topic: eventTopic, label: 'events' },
          { topic: registerRespTopic, label: 'register_resp' },
          { topic: deleteRespTopic, label: 'delete_resp' },
        ];
        const targetSubs = subs.length;
        let subOk = 0;
        let subErr = 0;

        const onSubDone = () => {
          if (subOk + subErr < targetSubs) return;

          // 两个订阅都完成后，再执行批量操作
          log.info('IoTDA 主题订阅已就绪，开始批量同步');

          // 启动时批量注册已有子设备
          batchRegisterDevices();

          // IoTDA 重连后重放当前设备状态（恢复影子）
          replayDeviceStates();

          // 重放待处理的拓扑操作（断连时缓存的注册/删除请求）
          if (pendingTopologyOps.length > 0) {
            log.info('开始同步离线期间的拓扑操作');
            for (const op of pendingTopologyOps.splice(0)) {
              log.info('重放拓扑');
              publishToIotda(op.topic, op.payload);
            }
          }
        };

        subs.forEach(({ topic, label }) => {
          iotdaClient.subscribe(topic, { qos: 1 }, (err) => {
            if (err) {
              log.error('订阅失败');
              subErr++;
            } else {
              log.info('已订阅');
              subOk++;
            }
            onSubDone();
          });
        });

        resolve();
      });

      iotdaClient.on('message', (topic, payload) => {
        const raw = payload.toString();
        if (topic.includes('/sys/events/') || topic.includes('/sys/gateway/')) {
          handlePlatformEvent(topic, raw);
        } else {
          handleCloudCommand(topic, payload);
        }
      });

      iotdaClient.on('error', (err) => {
        log.error('MQTT 错误');
      });

      iotdaClient.on('reconnect', () => {
        log.info('正在重连 IoTDA...');
      });

      iotdaClient.on('close', () => {
        connected = false;
        log.info('IoTDA 连接已关闭');
      });

      iotdaClient.on('offline', () => {
        connected = false;
        log.warn('IoTDA 连接离线');
      });
    });
  }

  function close() {
    return new Promise((resolve) => {
      // 清理所有待响应的命令
      for (const [msgId, entry] of iotdaPendingCommands) {
        clearTimeout(entry.timer);
        respondCommandError(entry.requestId, entry.commandName, 'gateway shutting down');
        iotdaPendingCommands.delete(msgId);
      }

      if (iotdaClient) {
        iotdaClient.end(false, {}, () => {
          connected = false;
          log.info('IoTDA 连接已关闭');
          resolve();
        });
      } else {
        resolve();
      }
    });
  }

  // =========================================================================
  // 返回控制器
  // =========================================================================

  return {
    connect,
    close,
    onDeviceRegistered,
    onDeviceDeleted,
    onStateMessage,
    onStatusMessage,
    get isConnected() { return connected; },
    // 暴露内部函数供测试使用
    _internal: {
      computeIotdaPassword,
      computeIotdaClientId,
      getUtcTimestamp,
      DEVICE_TYPE_TO_PRODUCT,
      DEVICE_TYPE_TO_SERVICE,
      DEVICE_TYPE_TO_PRODUCT,
      getProductId,
      getServiceId,
      buildPropertyReport,
      tryResolveCloudCommand,
      extractRequestId,
      BALTIMORE_ROOT_CA_PEM,
    },
  };
}

module.exports = { createIotdaGateway };
