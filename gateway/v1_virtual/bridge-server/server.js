/**
 * 智能家居虚拟网关桥接服务 (安全传输版)
 * ============================================
 * 职责：
 *   1. 提供 HTTPS REST API（面向 Web 前端/APP）
 *   2. 提供 WSS (WebSocket Secure) 实时推送（面向 Web 前端/APP）
 *   3. 作为 MQTTS 客户端连接 Mosquitto Broker（TLS 1.2）
 *   4. AES-128/256-GCM 数据层加解密（网关 ↔ ESP32 业务载荷）
 *   5. 在 HTTPS/WSS (camelCase) 与 MQTT (snake_case) 之间做字段映射
 * ============================================
 */

const express = require('express');
const http = require('http');
const https = require('https');
const fs = require('fs');
const path = require('path');
const crypto = require('crypto');
const { WebSocketServer } = require('ws');
const mqtt = require('mqtt');
const { createIotdaGateway } = require('./iotda-gateway');

// ==================== 配置 ====================

const CONFIG = {
  // HTTP/HTTPS 服务
  httpPort: parseInt(process.env.HTTP_PORT, 10) || 3000,   // 开发环境 HTTP
  httpsPort: parseInt(process.env.HTTPS_PORT, 10) || 3443, // 生产环境 HTTPS
  // HTTPS 证书（生产环境通过环境变量配置路径）
  tlsCertPath: process.env.TLS_CERT || path.join(__dirname, 'certs', 'server.crt'),
  tlsKeyPath: process.env.TLS_KEY || path.join(__dirname, 'certs', 'server.key'),
  // 是否启用 HTTPS（检测证书文件是否存在）
  enableHttps: (() => {
    try {
      const certPath = process.env.TLS_CERT || path.join(__dirname, 'certs', 'server.crt');
      const keyPath = process.env.TLS_KEY || path.join(__dirname, 'certs', 'server.key');
      return fs.existsSync(certPath) && fs.existsSync(keyPath);
    } catch (e) { return false; }
  })(),
  // Web 前端静态文件路径（容器内通过 WEB_ROOT 环境变量指定）
  webRoot: process.env.WEB_ROOT || path.join(__dirname, '..', '..', '..', 'software', 'web'),
  // MQTTS Broker 地址（TLS 1.2 安全连接）
  mqttBroker: process.env.MQTT_BROKER || 'mqtts://localhost:8883',
  // MQTT 客户端 ID
  mqttClientId: 'gateway_bridge_v1',
  // MQTT TLS 配置（CA 证书用于验证 Broker 身份）
  mqttCaPath: process.env.MQTT_CA || path.join(__dirname, 'certs', 'ca.crt'),
  // 指令超时（毫秒）
  cmdTimeout: 5000,
  // AES-GCM 加密配置（每设备独立 PSK）
  aes: {
    algorithm: 'aes-256-gcm',         // 统一 AES-256-GCM
    ivLength: 12,                     // GCM 推荐 12 字节 Nonce
    authTagLength: 16,                // 16 字节认证标签
  },
  // IoTDA 云端桥接配置（默认关闭，通过环境变量启用）
  iotda: {
    enabled: process.env.IOTDA_ENABLED === 'true' || process.env.IOTDA_ENABLED === '1',
    endpoint: process.env.IOTDA_ENDPOINT || '',
    gwDeviceId: process.env.IOTDA_GW_DEVICE_ID || 'example_gateway',
    gwSecret: process.env.IOTDA_GW_SECRET || '',
    cmdTimeout: parseInt(process.env.IOTDA_CMD_TIMEOUT, 10) || 5000,
    caCertPath: process.env.IOTDA_CA_CERT || path.join(__dirname, 'certs', 'iotda-ca.crt'),
  },
};

// ==================== 持久化辅助函数 ====================

function getDataDir() {
  const dir = process.env.GATEWAY_DATA_DIR || path.join(__dirname, 'data');
  if (!fs.existsSync(dir)) {
    fs.mkdirSync(dir, { recursive: true });
  }
  return dir;
}

function loadJsonFile(filename) {
  const filePath = path.join(getDataDir(), filename);
  try {
    if (fs.existsSync(filePath)) {
      return JSON.parse(fs.readFileSync(filePath, 'utf8'));
    }
  } catch (e) {
    throw new Error('无法读取设备数据，请检查备份与权限');
  }
  return null;
}

function saveJsonFile(filename, data) {
  const dir = getDataDir();
  const filePath = path.join(dir, filename);
  const tmpPath = filePath + '.tmp';
  try {
    fs.writeFileSync(tmpPath, JSON.stringify(data), { mode: 0o600 });
    fs.renameSync(tmpPath, filePath);
    return true;
  } catch (e) {
    console.error('[持久化] 保存失败', e.code);
    try { if (fs.existsSync(tmpPath)) fs.unlinkSync(tmpPath); } catch (_) { /* ignore */ }
  }
}

function loadPersistedData() {
  let keyCount = 0, deletedCount = 0, cacheCount = 0;

  const snapshot = loadJsonFile('registry.json');
  if (snapshot && (!snapshot.keys || !snapshot.cache || !Array.isArray(snapshot.deleted))) {
    throw new Error('设备数据格式无效');
  }
  const keysData = snapshot ? snapshot.keys : loadJsonFile('deviceKeys.json');
  if (keysData) {
    for (const [deviceId, keyBase64] of Object.entries(keysData)) {
      try {
        const keyBuf = Buffer.from(keyBase64, 'base64');
        if (keyBuf.length === 32 && keyBuf.some(b => b !== 0)) {
          deviceKeys.set(deviceId, keyBuf);
        }
      } catch (_) { /* 跳过损坏的条目 */ }
    }
    keyCount = deviceKeys.size;
  }

  const deletedData = snapshot ? snapshot.deleted : loadJsonFile('deletedDevices.json');
  if (deletedData && Array.isArray(deletedData)) {
    for (const id of deletedData) {
      deletedDevices.add(id);
    }
    deletedCount = deletedDevices.size;
  }

  const cacheData = snapshot ? snapshot.cache : loadJsonFile('deviceCache.json');
  if (cacheData) {
    for (const [deviceId, entry] of Object.entries(cacheData)) {
      deviceCache.set(deviceId, entry);
    }
    cacheCount = deviceCache.size;
  }

  return { keyCount, deletedCount, cacheCount };
}

// A single atomic rename commits cache, deletion markers and device keys together.
function saveDeviceCache() {
  return saveJsonFile('registry.json', {
    keys: Object.fromEntries(Array.from(deviceKeys, ([id, key]) => [id, key.toString('base64')])),
    cache: Object.fromEntries(deviceCache),
    deleted: Array.from(deletedDevices),
  });
}

function commitDevice(id, device, key, blocked, res) {
  const oldDevice = deviceCache.get(id);
  const oldKey = deviceKeys.get(id);
  const oldBlocked = deletedDevices.has(id);
  function update(record, secret, deleted) {
    if (record) deviceCache.set(id, record);
    else deviceCache.delete(id);
    if (secret) deviceKeys.set(id, secret);
    else deviceKeys.delete(id);
    if (deleted) deletedDevices.add(id);
    else deletedDevices.delete(id);
  }
  update(device, key, blocked);
  try {
    if (saveDeviceCache()) return true;
  } catch { /* directory creation failed */ }
  update(oldDevice, oldKey, oldBlocked);
  res.status(503).json({ code: 503, message: '设备数据保存失败', timestamp: Date.now(), data: null });
  return false;
}

// ==================== 设备缓存 ====================

/**
 * 设备状态缓存
 * key: deviceId
 * value: { deviceId, deviceType, online, lastUpdateTime, state }
 */
const deviceCache = new Map();

/**
 * 设备 AES 密钥存储（每设备独立 PSK）
 * key: deviceId
 * value: Buffer (32 字节 AES-256 密钥)
 *
 * 密钥来源：APP 通过 HUKS 生成 → BLE 下发 ESP32 → HTTPS 注册时同步至网关
 */
const deviceKeys = new Map();

/**
 * 已删除设备黑名单
 *
 * APP 调用 DELETE /api/v1/devices/:deviceId 后，deviceId 加入此集合。
 * MQTT 消息处理器（handleStateMessage / handleStatusMessage）检查此集合，
 * 若设备已被删除则忽略消息，避免物理设备持续上报时静默重建条目。
 * 设备重新配网注册时从此集合中移除。
 */
const deletedDevices = new Set();

/**
 * 待响应的指令 Map
 * key: msg_id
 * value: { resolve, reject, timer }
 */
const pendingCommands = new Map();

// ==================== 字段映射 ====================

/**
 * 将 MQTT 的 snake_case state 转换为 Web 的 camelCase
 */
function stateSnakeToCamel(deviceType, mqttState) {
  if (!mqttState) return {};

  const mapping = {
    light:       { power_state: 'powerState', auto_mode: 'autoMode', pir_triggered: 'pirTriggered' },
    door:        { status: 'status', angle: 'angle' },
    air_conditioner: { power: 'power', mode: 'mode', temperature: 'temperature', fan_speed: 'fanSpeed', swing: 'swing' },
    temp_humidity:   { temperature: 'temperature', humidity: 'humidity', report_interval: 'reportInterval' },
  };

  const map = mapping[deviceType] || {};
  const camelState = {};
  for (const [snakeKey, camelKey] of Object.entries(map)) {
    if (Object.hasOwn(mqttState, snakeKey)) {
      const raw = mqttState[snakeKey];
      // 门锁 status：MQTT 为 "open"/"close" → App 为 bool
      if (deviceType === 'door' && snakeKey === 'status' && typeof raw === 'string') {
        camelState[camelKey] = raw === 'open';
      } else {
        camelState[camelKey] = raw;
      }
    }
  }
  // 保留未映射但在映射表中的原始键（以防有新字段）
  return camelState;
}

/**
 * 将 Web 的 camelCase params 转换为 MQTT 的 snake_case
 */
function paramsCamelToSnake(action, camelParams) {
  if (!camelParams) return {};

  const mapping = {
    set_power:  { powerState: 'power_state' },
    set_auto_mode: { autoMode: 'auto_mode' },
    set_door:   {}, // status 值需要转换，无键名映射
    set_ac:     { fanSpeed: 'fan_speed' },
    set_temprh: { reportInterval: 'report_interval' },
  };

  const map = mapping[action] || {};
  const snakeParams = {};
  for (const [camelKey, snakeKey] of Object.entries(map)) {
    if (camelParams[camelKey] !== undefined) {
      snakeParams[snakeKey] = camelParams[camelKey];
    }
  }
  // 未在映射中的键，原样保留
  for (const key of Object.keys(camelParams)) {
    if (map[key] === undefined && !Object.values(map).includes(key)) {
      // 门锁 set_door：App 的 status 是 bool → MQTT 的 status 是 "open"/"close"
      if (action === 'set_door' && key === 'status' && typeof camelParams[key] === 'boolean') {
        snakeParams[key] = camelParams[key] ? 'open' : 'close';
      } else {
        snakeParams[key] = camelParams[key];
      }
    }
  }
  return snakeParams;
}

// ==================== AES-GCM 加解密 ====================

/**
 * 获取设备的 AES 密钥 Buffer
 *
 * Only registered devices have a usable key.
 */
function getAesKey(deviceId) {
  const key = deviceKeys.get(deviceId);
  if (!key || deletedDevices.has(deviceId)) throw new Error('设备未注册');
  return key;
}

/**
 * AES-256-GCM 加密
 * @param {string|object} plaintext - 明文（字符串或对象）
 * @param {string} [deviceId] - 目标设备 ID，用于获取独立密钥
 * @returns {Object} { ciphertext: string (hex), iv: string (hex), authTag: string (hex) }
 */
function aesEncrypt(plaintext, deviceId) {
  const key = getAesKey(deviceId);
  const iv = crypto.randomBytes(CONFIG.aes.ivLength);
  const cipher = crypto.createCipheriv(CONFIG.aes.algorithm, key, iv, {
    authTagLength: CONFIG.aes.authTagLength,
  });

  const payload = typeof plaintext === 'object' ? JSON.stringify(plaintext) : plaintext;
  let encrypted = cipher.update(payload, 'utf8', 'hex');
  encrypted += cipher.final('hex');
  const authTag = cipher.getAuthTag();

  return {
    ciphertext: encrypted,
    iv: iv.toString('hex'),
    authTag: authTag.toString('hex'),
  };
}

/**
 * AES-256-GCM 解密
 * @param {Object} encryptedData - { ciphertext, iv, authTag }
 * @param {string} [deviceId] - 来源设备 ID，用于获取独立密钥
 * @returns {string} 解密后的明文字符串
 */
function aesDecrypt(encryptedData, deviceId) {
  const key = getAesKey(deviceId);
  const { iv: nonce, authTag: tagHex, ciphertext: bodyHex } = encryptedData;
  if (![nonce, tagHex, bodyHex].every(v => typeof v === 'string' && /^(?:[0-9a-f]{2})+$/i.test(v))
      || nonce.length !== 24 || tagHex.length !== 32) throw new Error('无效消息');
  const iv = Buffer.from(encryptedData.iv, 'hex');
  const authTag = Buffer.from(encryptedData.authTag, 'hex');

  const decipher = crypto.createDecipheriv(CONFIG.aes.algorithm, key, iv, {
    authTagLength: CONFIG.aes.authTagLength,
  });
  decipher.setAuthTag(authTag);

  let decrypted = decipher.update(encryptedData.ciphertext, 'hex', 'utf8');
  decrypted += decipher.final('utf8');
  return decrypted;
}

// ==================== MQTTS 客户端 ====================

// MQTTS 客户端（延迟初始化，仅在直接运行时连接；require 时不连接）
let mqttClient = null;

// IoTDA 云端网关桥接（延迟初始化）
let iotdaGateway = null;

function receiveMessage(topic, payload) {
  const match = /^smarthome\/device\/([^/]+)\/(state|status)$/.exec(topic);
  if (!match || payload.length > 16384) return;
  const [, deviceId, type] = match;
  let data;
  try {
    const envelope = JSON.parse(payload.toString());
    data = JSON.parse(aesDecrypt(envelope, deviceId));
    if (!data || typeof data !== 'object' || Array.isArray(data)) return;
  } catch {
    console.warn('[MQTTS] 已丢弃未注册或验证失败的消息');
    return;
  }
  if (type === 'state') {
    if (!data.state || typeof data.state !== 'object' || Array.isArray(data.state)) return;
    handleStateMessage(deviceId, data);
  } else if (['online', 'offline'].includes(data.status)) {
    handleStatusMessage(deviceId, data);
  }
}

function initMqttClient() {
  const mqttOptions = {
    clientId: CONFIG.mqttClientId,
    clean: false,       // 持久会话
    keepalive: 30,
    reconnectPeriod: 5000,
    // TLS 配置：CA 证书用于验证 Broker 身份
    ca: [fs.readFileSync(CONFIG.mqttCaPath)],
    rejectUnauthorized: true,
    minVersion: 'TLSv1.2',
  };
  if (new URL(CONFIG.mqttBroker).protocol !== 'mqtts:') {
    throw new Error('MQTT_BROKER 必须使用 mqtts://');
  }

  mqttClient = mqtt.connect(CONFIG.mqttBroker, mqttOptions);

  mqttClient.on('connect', () => {
    console.log('[MQTTS] 已安全连接 Broker');
    mqttClient.subscribe('smarthome/device/+/state', { qos: 1 });
    mqttClient.subscribe('smarthome/device/+/status', { qos: 1 });
    console.log('[MQTTS] 已订阅: smarthome/device/+/state, smarthome/device/+/status');
  });

  mqttClient.on('message', receiveMessage);

  mqttClient.on('error', (err) => {
    console.error('[MQTTS] 连接错误', err.code);
  });

  mqttClient.on('reconnect', () => {
    console.log('[MQTTS] 正在重连...');
  });

  mqttClient.on('close', () => {
    console.log('[MQTTS] 连接已关闭');
  });
}

/**
 * 处理设备状态消息（/state）
 */
function handleStateMessage(deviceId, data) {
  // 已删除设备忽略 MQTT 消息，避免静默重建条目
  if (deletedDevices.has(deviceId)) {
    return;
  }

  // 更新缓存
  const cached = deviceCache.get(deviceId) || {
    deviceId,
    deviceType: inferDeviceType(deviceId),
  };
  // 成功解密 state 消息说明设备一定在线（AES-GCM decrypt 成功 = 密钥匹配 + 设备活跃）
  cached.online = true;

  // 更新缓存：合并而非全量覆盖。
  // ESP32 遥测上报只含 temperature/humidity，不含 report_interval；
  // 若全量覆盖会清掉 ACK 命令（set_temprh）刚写入缓存的 reportInterval，
  // 导致 APP 修改上报间隔后，影子/缓存立即回退到旧值。
  if (data.state) {
    const converted = stateSnakeToCamel(cached.deviceType, data.state);
    cached.state = Object.assign({}, cached.state, converted);
  }
  cached.lastUpdateTime = data.timestamp || Date.now();

  deviceCache.set(deviceId, cached);
  saveDeviceCache();

  // 处理 ACK 响应（reply_to_msg_id 存在时）
  if (data.reply_to_msg_id && pendingCommands.get(data.reply_to_msg_id)?.deviceId === deviceId) {
    const pending = pendingCommands.get(data.reply_to_msg_id);
    clearTimeout(pending.timer);
    pendingCommands.delete(data.reply_to_msg_id);

    if (data.code === 200) {
      pending.resolve({
        deviceId,
        state: cached.state,
      });
    } else {
      pending.reject(new Error(data.msg || '设备执行失败'));
    }
  }

  // 推送 WebSocket 事件
  broadcastWS({
    eventType: 'DEVICE_STATE_CHANGED',
    data: {
      deviceId,
      state: cached.state,
      updateTime: cached.lastUpdateTime,
    },
  });

  // 通知 IoTDA 云端网关（属性镜像上报）
  if (iotdaGateway) {
    iotdaGateway.onStateMessage(deviceId, data, cached.state);
  }
}

/**
 * 处理设备状态消息（/status 在线/离线）
 */
function handleStatusMessage(deviceId, data) {
  // 已删除设备忽略 MQTT 消息，避免静默重建条目
  if (deletedDevices.has(deviceId)) {
    return;
  }

  const cached = deviceCache.get(deviceId) || {
    deviceId,
    deviceType: inferDeviceType(deviceId),
  };

  cached.online = data.status === 'online';
  cached.lastUpdateTime = data.timestamp || Date.now();

  deviceCache.set(deviceId, cached);
  saveDeviceCache();

  // 推送 WebSocket 事件
  broadcastWS({
    eventType: 'DEVICE_STATUS_CHANGED',
    data: {
      deviceId,
      online: cached.online,
      reason: cached.online ? 'online' : 'offline_lwt',
      updateTime: cached.lastUpdateTime,
    },
  });

  // 通知 IoTDA 云端网关（在线状态同步）
  if (iotdaGateway) {
    iotdaGateway.onStatusMessage(deviceId, data, cached.online);
  }
}

/**
 * 根据 deviceId 推断设备类型
 */
function inferDeviceType(deviceId) {
  if (deviceId.startsWith('light')) return 'light';
  if (deviceId.startsWith('door')) return 'door';
  if (deviceId.startsWith('air_conditioner')) return 'air_conditioner';
  if (deviceId.startsWith('temp')) return 'temp_humidity';
  return 'unknown';
}

// ==================== HTTP 服务 ====================

const app = express();
// The bundled dashboard is same-origin. Native clients do not require CORS.
function sameOrigin(req) {
  const origin = req.headers.origin;
  if (!origin) return true;
  const scheme = req.socket.encrypted ? 'https' : 'http';
  return origin === scheme + '://' + req.headers.host;
}
app.use((req, res, next) => {
  if (!sameOrigin(req)) return res.sendStatus(403);
  next();
});
app.use(express.json({ limit: '16kb' }));
app.use((err, req, res, next) => {
  const code = err.status === 413 ? 413 : 400;
  res.status(code).json({ code, message: '请求体无效', data: null, timestamp: Date.now() });
});

// 启动时加载持久化数据
const persisted = loadPersistedData();

// 静态文件服务（Web 前端）
app.use(express.static(CONFIG.webRoot));

// SPA fallback
app.get('/', (req, res) => {
  res.sendFile(path.join(CONFIG.webRoot, 'index.html'));
});

/**
 * GET /api/v1/health
 * 健康检查端点，供 APP 验证网关连接后直接标记 connectionStatus
 */
app.get('/api/v1/health', (req, res) => {
  res.json({ code: 200, message: 'ok', timestamp: Date.now() });
});

/**
 * GET /api/v1/devices
 * 拉取所有设备列表及最新状态
 */
app.get('/api/v1/devices', (req, res) => {
  const list = [];
  for (const [deviceId, cached] of deviceCache) {
    list.push({
      deviceId: cached.deviceId,
      deviceType: cached.deviceType,
      online: cached.online ?? false,
      lastUpdateTime: cached.lastUpdateTime || Date.now(),
      state: cached.state || {},
    });
  }

  // 如果没有缓存设备，返回预设的 door_01 信息
  if (list.length === 0) {
    // 仅开发阶段使用：提示 App 可正常连接
    // PROD 时注释掉这段代码
    list.push({
      deviceId: 'door_01',
      deviceType: 'door',
      online: false,
      lastUpdateTime: Date.now(),
      state: { status: 'unknown', angle: 0 },
    });
  }

  res.json({
    code: 200,
    message: 'Success',
    timestamp: Date.now(),
    data: {
      total: list.length,
      list,
    },
  });
});

/**
 * POST /api/v1/devices/register
 * 新设备注册（含 AES 密钥同步）
 */
app.post('/api/v1/devices/register', (req, res) => {
  const { deviceId, deviceType, macAddress, localIp, aesKey, room, version } = req.body || {};
  const validId = value => typeof value === 'string' && /^[a-zA-Z0-9][a-zA-Z0-9_-]{0,63}$/.test(value);
  const validMeta = [room, version, macAddress, localIp].every(value =>
    value == null || (typeof value === 'string' && value.length <= 128));
  const key = typeof aesKey === 'string' ? Buffer.from(aesKey, 'base64') : null;
  if (!validId(deviceId) || !validId(deviceType) || !validMeta ||
      !key || key.length !== 32 || key.toString('base64') !== aesKey || key.every(b => b === 0)) {
    return res.status(400).json({ code: 400, message: '设备信息或密钥无效', timestamp: Date.now(), data: null });
  }
  const existing = deviceCache.get(deviceId);
  const sameDevice = existing?.deviceType === deviceType && deviceKeys.get(deviceId)?.equals(key);
  const device = {
    deviceId, deviceType, macAddress: macAddress || '', localIp: localIp || '',
    room: room || '默认房间', version: version || '1.0.0',
    online: sameDevice ? !!existing.online : false, registeredAt: Date.now(),
  };
  if (!commitDevice(deviceId, device, key, false, res)) return;

  // 通知 WebSocket 客户端
  broadcastWS({
    eventType: 'DEVICE_REGISTERED',
    data: {
      deviceId,
      deviceType,
      room: room || '默认房间',
    },
  });

  // 通知 IoTDA 云端网关（注册子设备拓扑）
  if (iotdaGateway) {
    iotdaGateway.onDeviceRegistered({ deviceId, deviceType });
  }

  res.status(201).json({
    code: 201,
    message: 'Device registered successfully',
    timestamp: Date.now(),
    data: {
      deviceId,
      registeredAt: new Date().toISOString(),
    },
  });
});

/**
 * DELETE /api/v1/devices/:deviceId
 * 删除设备注册信息（同步清除 deviceCache 和 deviceKeys）
 */
app.delete('/api/v1/devices/:deviceId', (req, res) => {
  const { deviceId } = req.params;

  if (!deviceCache.has(deviceId)) {
    return res.status(404).json({
      code: 404,
      message: '设备不存在',
      timestamp: Date.now(),
      data: null,
    });
  }

  // 在删除前捕获设备类型（供 IoTDA 钩子使用）
  const cached = deviceCache.get(deviceId);
  const deletedDeviceType = (cached && cached.deviceType) || inferDeviceType(deviceId);

  if (!commitDevice(deviceId, null, null, true, res)) return;

  // 通知所有 WSS 客户端设备已删除
  broadcastWS({
    eventType: 'DEVICE_REMOVED',
    data: { deviceId },
  });

  // 通知 IoTDA 云端网关（删除子设备拓扑）
  if (iotdaGateway) {
    iotdaGateway.onDeviceDeleted(deviceId, deletedDeviceType);
  }

  res.json({
    code: 200,
    message: '设备已删除',
    timestamp: Date.now(),
    data: { deviceId },
  });
});

/**
 * POST /api/v1/devices/:deviceId/restore
 * 恢复已删除的设备（从黑名单中移除，允许 MQTT 消息重新创建条目）
 */
app.post('/api/v1/devices/:deviceId/restore', (req, res) => {
  const { deviceId } = req.params;

  if (!deletedDevices.has(deviceId)) {
    return res.status(404).json({
      code: 404,
      message: '设备不在黑名单中，无需恢复',
      timestamp: Date.now(),
      data: null,
    });
  }

  if (!commitDevice(deviceId, null, null, false, res)) return;

  res.json({
    code: 200,
    message: '设备已恢复',
    timestamp: Date.now(),
    data: { deviceId },
  });
});

/**
 * POST /api/v1/devices/:deviceId/action
 * 下发控制指令
 */
app.post('/api/v1/devices/:deviceId/action', async (req, res) => {
  const { deviceId } = req.params;
  const { action, params } = req.body || {};

  if (typeof action !== 'string' || !action) {
    return res.status(400).json({
      code: 400,
      message: '缺少 action 字段',
      timestamp: Date.now(),
      data: null,
    });
  }

  if (!deviceKeys.has(deviceId) || deletedDevices.has(deviceId)) {
    return res.status(404).json({ code: 404, message: '设备未注册', timestamp: Date.now(), data: null });
  }
  if (!mqttClient?.connected) {
    return res.status(503).json({ code: 503, message: 'MQTT 服务未连接', timestamp: Date.now(), data: null });
  }

  // 生成唯一 msg_id
  const msgId = `gw_${Date.now()}_${Math.random().toString(36).substr(2, 6)}`;

  // 转换 params 为 snake_case
  const snakeParams = paramsCamelToSnake(action, params || {});

  const cmdPayload = {
    msg_id: msgId,
    action,
    params: snakeParams,
  };

  const topic = `smarthome/device/${deviceId}/cmd`;

  // AES-GCM 加密业务载荷（按设备 ID 查密钥）
  const encryptedPayload = aesEncrypt(cmdPayload, deviceId);
  const mqttMessage = JSON.stringify(encryptedPayload);


  // 发布加密指令
  mqttClient.publish(topic, mqttMessage, { qos: 1, retain: false });

  // 等待 ACK 响应
  try {
    const result = await new Promise((resolve, reject) => {
      const timer = setTimeout(() => {
        pendingCommands.delete(msgId);
        reject(new Error('设备响应超时'));
      }, CONFIG.cmdTimeout);

      pendingCommands.set(msgId, { deviceId, resolve, reject, timer });
    });

    res.json({
      code: 200,
      message: '指令执行成功',
      timestamp: Date.now(),
      data: {
        deviceId,
        state: result.state,
      },
    });
  } catch (err) {
    res.status(504).json({
      code: 504,
      message: err.message || '设备响应超时',
      timestamp: Date.now(),
      data: null,
    });
  }
});

// ==================== WebSocket 服务 ====================

/**
 * WebSocket 客户端集合（HTTP 和 HTTPS 的 WSS 实例共享同一客户端池，
 * 保证无论 APP 通过 HTTP 还是 HTTPS 连接都能收到广播事件）
 */
const wsClients = new Set();

/**
 * 在指定 server 上挂载 WebSocket 服务
 */
function mountWebSocket(server, label) {
  const wss = new WebSocketServer({
    server,
    path: '/api/v1/ws',
    verifyClient: ({ req }) => sameOrigin(req),
    perMessageDeflate: false,  // 禁用压缩扩展，兼容 HarmonyOS @ohos.net.webSocket
  });

  wss.on('connection', (ws, req) => {
    const clientIp = req.socket.remoteAddress;
    wsClients.add(ws);

    // 发送当前所有设备状态（同步初始数据）
    const deviceList = [];
    for (const [, cached] of deviceCache) {
      deviceList.push({
        deviceId: cached.deviceId,
        deviceType: cached.deviceType,
        online: cached.online ?? false,
        lastUpdateTime: cached.lastUpdateTime || Date.now(),
        state: cached.state || {},
      });
    }
    ws.send(JSON.stringify({
      eventType: 'INITIAL_SYNC',
      data: { devices: deviceList },
    }));

    // 处理客户端文本消息（心跳 ping/pong）
    ws.on('message', (data) => {
      const msg = data.toString();
      if (msg === 'ping') {
        ws.send('pong');
      }
    });

    // 服务端心跳：30s 发送协议层 Ping 帧保活
    const pingTimer = setInterval(() => {
      if (ws.readyState === 1) {
        ws.ping();
      }
    }, 30000);

    ws.on('close', () => {
      clearInterval(pingTimer);
      wsClients.delete(ws);
    });

    ws.on('error', (err) => {
      clearInterval(pingTimer);
      console.error(`[${label}] 连接异常`);
      wsClients.delete(ws);
    });
  });
}

/**
 * 向所有 WebSocket 客户端广播消息（HTTP 和 HTTPS 共用）
 */
function broadcastWS(data) {
  const payload = JSON.stringify(data);
  for (const ws of wsClients) {
    if (ws.readyState === 1) { // WebSocket.OPEN
      ws.send(payload);
    }
  }
}

// HTTP/WS 服务（端口 3000）—— 与 HTTPS/WSS 并列的通信协议
const httpServer = http.createServer(app);
mountWebSocket(httpServer, 'HTTP/WS');

// HTTPS/WSS 服务（端口 3443）—— 与 HTTP/WS 并列的通信协议，证书存在时启用
let httpsServer = null;
if (CONFIG.enableHttps) {
  try {
    const tlsOptions = {
      cert: fs.readFileSync(CONFIG.tlsCertPath),
      key: fs.readFileSync(CONFIG.tlsKeyPath),
      minVersion: 'TLSv1.2',
      ciphers: 'ECDHE-RSA-AES256-GCM-SHA384:ECDHE-RSA-AES128-GCM-SHA256',
    };
    httpsServer = https.createServer(tlsOptions, app);
    mountWebSocket(httpsServer, 'HTTPS/WSS');
  } catch (err) {
    console.warn('[TLS] 证书加载失败');
  }
}

// ==================== 启动 ====================

// 仅在直接运行时启动服务器（node server.js），require 时不启动
if (require.main === module) {
  if (!httpsServer) throw new Error('缺少有效的 HTTPS 证书，拒绝启动');
  initMqttClient();

  // 初始化 IoTDA 云端网关桥接（IOTDA_ENABLED=true 时启用）
  if (CONFIG.iotda.enabled && CONFIG.iotda.endpoint && CONFIG.iotda.gwSecret) {
    iotdaGateway = createIotdaGateway({
      deviceCache,
      deviceKeys,
      deletedDevices,
      aesEncrypt,
      aesDecrypt,
      stateSnakeToCamel,
      paramsCamelToSnake,
      inferDeviceType,
      localMqttPublish: (topic, message, opts) => {
        if (mqttClient && mqttClient.connected) {
          mqttClient.publish(topic, message, opts);
        }
      },
    });
    iotdaGateway.connect().catch(err => {
      console.error('[IoTDA] 初始化失败');
    });
  }

  // 始终启动 HTTP 服务（端口 3000）
  httpServer.listen(CONFIG.httpPort, process.env.HTTP_BIND || '127.0.0.1', () => {
  console.log('='.repeat(55));
  console.log('  智能家居虚拟网关桥接服务');
  console.log('='.repeat(55));
  console.log('  APP ↔ 网关通信协议:');
  console.log(`    HTTP/WS:    http://localhost:${CONFIG.httpPort}  /  ws://localhost:${CONFIG.httpPort}/api/v1/ws`);
  if (CONFIG.enableHttps) {
    console.log(`    HTTPS/WSS:  https://localhost:${CONFIG.httpsPort} / wss://localhost:${CONFIG.httpsPort}/api/v1/ws  (TLS 1.2)`);
  } else {
    console.log(`    HTTPS/WSS:  (未启用 — 需配置 TLS 证书)`);
  }
  console.log('  ——————————————');
  console.log('  网关 ↔ 设备通信协议:');
  console.log(`    AES-GCM:    ${CONFIG.aes.algorithm.toUpperCase()} 数据层加密（每设备独立 PSK）`);
  console.log('  ——————————————');
  console.log(`  持久化恢复:   ${persisted.keyCount} 个密钥, ${persisted.cacheCount} 个设备`);
  console.log('='.repeat(55));
  if (!CONFIG.enableHttps) {
    console.warn('⚠️  生产环境请配置 TLS 证书以启用 HTTPS/WSS！');
  }
});

// HTTPS/WSS 服务（端口 3443，证书可用时监听）
if (httpsServer) {
  httpsServer.listen(CONFIG.httpsPort, () => {});
}

// 优雅退出
process.on('SIGINT', () => {
  console.log('\n[网关] 正在关闭...');
  if (iotdaGateway) { try { iotdaGateway.close(); } catch (_) { /* ignore */ } }
  if (mqttClient) mqttClient.end();
  httpServer.close();
  if (httpsServer) httpsServer.close();
  process.exit(0);
});
} // if (require.main === module)

// ==================== 导出（供测试使用） ====================

module.exports = {
  getDataDir,
  loadJsonFile,
  saveJsonFile,
  loadPersistedData,
  receiveMessage,
  saveDeviceCache,
  getAesKey,
  aesEncrypt,
  aesDecrypt,
  app,
  deviceKeys,
  deviceCache,
  deletedDevices,
  CONFIG,
};
