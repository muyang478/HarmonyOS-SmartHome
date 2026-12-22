/**
 * 智能家居控制面板 - 主应用逻辑
 * ============================================
 * 架构特点:
 *   1. DeviceRegistry: 设备类型注册中心，新增设备类型只需注册渲染器
 *   2. WebSocket 实时通信，自动重连
 *   3. HTTP API 用于控制指令下发
 *   4. Toast 通知系统
 * ============================================
 */

// ==================== 配置 ====================

const CONFIG = {
  // 桥接服务地址（与 server.js 端口一致）
  apiBase: window.location.origin,
  wsUrl: `${window.location.protocol === 'https:' ? 'wss:' : 'ws:'}//${window.location.host}/api/v1/ws`,
  // 重连间隔（毫秒）
  wsReconnectInterval: 3000,
  // Toast 显示时长（毫秒）
  toastDuration: 4000,
};

// ==================== Toast 通知系统 ====================

class ToastManager {
  constructor() {
    this.container = document.createElement('div');
    this.container.className = 'toast-container';
    document.body.appendChild(this.container);
  }

  show(message, type = 'info') {
    const toast = document.createElement('div');
    toast.className = `toast ${type}`;
    toast.textContent = message;
    this.container.appendChild(toast);

    setTimeout(() => {
      toast.style.opacity = '0';
      toast.style.transform = 'translateX(100%)';
      toast.style.transition = '0.3s ease';
      setTimeout(() => toast.remove(), 300);
    }, CONFIG.toastDuration);
  }

  success(msg) { this.show(msg, 'success'); }
  error(msg)   { this.show(msg, 'error'); }
  warning(msg) { this.show(msg, 'warning'); }
  info(msg)    { this.show(msg, 'info'); }
}

const toast = new ToastManager();

// ==================== 设备注册中心 ====================

/**
 * DeviceRegistry - 设备类型注册中心
 * 
 * 扩展新设备类型只需:
 *   1. 调用 DeviceRegistry.register('deviceType', { icon, name, renderState, renderActions })
 *   2. 设备卡片会自动渲染
 */
const DeviceRegistry = {
  _renderers: {},

  /**
   * 注册设备类型渲染器
   * @param {string} deviceType - 设备类型标识
   * @param {object} renderer   - 渲染器配置
   * @param {string} renderer.icon          - 卡片图标（emoji）
   * @param {string} renderer.iconClass      - 图标 CSS 类名
   * @param {Function} renderer.renderState  - 渲染状态 HTML (device) => htmlString
   * @param {Function} renderer.renderActions- 渲染操作按钮 HTML (device, onAction) => htmlString
   */
  register(deviceType, renderer) {
    this._renderers[deviceType] = renderer;
  },

  /**
   * 获取渲染器
   */
  get(deviceType) {
    return this._renderers[deviceType] || this._renderers['unknown'];
  },
};

// ==================== 空调控制常量 ====================

const AC_CAPS = {
  modeMap: { cool: '制冷', heat: '制热', dehumidify: '除湿', fan: '送风', auto: '自动' },
  modes: ['cool', 'heat', 'dehumidify', 'fan', 'auto'],
  tempMin: 16, tempMax: 30,
  fanMap: { auto: '自动', low: '低', mid: '中', high: '高' },
  fanSpeeds: ['auto', 'low', 'mid', 'high'],
  swingMap: { auto: '自动', down: '下', mid: '中', up: '上' },
  swings: ['auto', 'down', 'mid', 'up'],
};

// ==================== 注册各设备类型 ====================

// --- 门锁设备 ---
DeviceRegistry.register('door', {
  icon: '🚪',
  iconClass: 'door',
  renderState(device) {
    const state = device.state || {};
    const status = state.status || 'unknown';
    const angle  = state.angle ?? 0;
    const statusText = status === 'open' ? '已开门' : status === 'close' ? '已关门' : '未知';
    const statusClass = status === 'open' ? 'open' : status === 'close' ? 'close' : '';

    return `
      <div class="status-row">
        <span class="status-label">当前状态</span>
        <span class="status-value ${statusClass}">${statusText}</span>
      </div>
      <div class="angle-display">
        <span class="status-label">舵机角度</span>
        <div class="angle-bar">
          <div class="angle-fill" style="width:${(angle / 180) * 100}%"></div>
        </div>
        <span class="angle-value">${angle}°</span>
      </div>
      <div class="update-time">更新: ${formatTime(device.lastUpdateTime)}</div>
    `;
  },
  renderActions(device, onAction) {
    const disabled = !device.online;
    const state = device.state || {};
    const isOpen = state.status === 'open';
    return `
      <button class="btn ${isOpen ? 'btn-warning' : 'btn-success'}" ${disabled ? 'disabled' : ''}
              onclick="onDeviceAction('${device.deviceId}', 'set_door', {status:'${isOpen ? 'close' : 'open'}',angle:${isOpen ? 0 : 90}})">
        ${isOpen ? '🔒 关门' : '🔓 开门'}
      </button>
    `;
  },
});

// --- 智能灯设备（继电器 + PIR 红外检测模块） ---
DeviceRegistry.register('light', {
  icon: '💡',
  iconClass: 'light',
  renderState(device) {
    const state = device.state || {};
    const powerOn   = state.powerState === 1;
    const autoMode  = state.autoMode === 1;
    const pirTriggered = state.pirTriggered === 1;
    return `
      <div class="status-row">
        <span class="status-label">开关状态</span>
        <span class="status-value ${powerOn ? 'open' : ''}">${powerOn ? '已开灯' : '已关灯'}</span>
      </div>
      <div class="status-row">
        <span class="status-label">自动模式</span>
        <span class="status-value ${autoMode ? 'open' : ''}">${autoMode ? '已启用' : '已关闭'}</span>
      </div>
      ${autoMode ? `
      <div class="status-row pir-row">
        <span class="status-label">PIR 检测</span>
        <span class="status-value ${pirTriggered ? 'open' : ''}">${pirTriggered ? '🔴 有人' : '⚫ 无人'}</span>
      </div>` : ''}
      <div class="update-time">更新: ${formatTime(device.lastUpdateTime)}</div>
    `;
  },
  renderActions(device, onAction) {
    const disabled = !device.online;
    const state = device.state || {};
    const powerOn  = state.powerState === 1;
    const autoMode = state.autoMode === 1;
    return `
      <button class="btn ${powerOn ? 'btn-warning' : 'btn-success'}" ${disabled ? 'disabled' : ''}
              onclick="onDeviceAction('${device.deviceId}', 'set_power', {powerState:${powerOn ? 0 : 1}})">
        ${powerOn ? '💡 关灯' : '💡 开灯'}
      </button>
      <button class="btn ${autoMode ? 'btn-primary' : 'btn-outline'}" ${disabled ? 'disabled' : ''}
              onclick="onDeviceAction('${device.deviceId}', 'set_auto_mode', {autoMode:${autoMode ? 0 : 1}})">
        ${autoMode ? '🤖 关闭自动' : '🤖 开启自动'}
      </button>
    `;
  },
});

// --- 温湿度传感器 ---
DeviceRegistry.register('temp_humidity', {
  icon: '🌡️',
  iconClass: 'temp',
  renderState(device) {
    const state = device.state || {};
    return `
      <div class="status-row">
        <span class="status-label">温度</span>
        <span class="status-value temp-value">${state.temperature ?? '--'}°C</span>
      </div>
      <div class="status-row">
        <span class="status-label">湿度</span>
        <span class="status-value humidity-value">${state.humidity ?? '--'}%RH</span>
      </div>
      <div class="update-time">更新: ${formatTime(device.lastUpdateTime)}</div>
    `;
  },
  renderActions(device) {
    const disabled = !device.online;
    return `
      <button class="btn btn-outline btn-sm" ${disabled ? 'disabled' : ''}
              onclick="onConfigReportInterval('${device.deviceId}')">
        ⚙️ 配置间隔
      </button>
    `;
  },
});

// --- 空调设备 ---
DeviceRegistry.register('air_conditioner', {
  icon: '❄️',
  iconClass: 'ac',
  renderState(device) {
    const state = device.state || {};
    const modeText  = AC_CAPS.modeMap[state.mode] || state.mode || '--';
    const fanText   = AC_CAPS.fanMap[state.fanSpeed] || state.fanSpeed || '--';
    const swingText = AC_CAPS.swingMap[state.swing] || state.swing || '--';
    return `
      <div class="status-row">
        <span class="status-label">状态</span>
        <span class="status-value">${state.power ? '开机' : '关机'}</span>
      </div>
      <div class="status-row">
        <span class="status-label">模式</span>
        <span class="status-value">${modeText}</span>
      </div>
      <div class="status-row temp-display">
        <span class="status-label">温度</span>
        <span class="status-value temp-value">${state.temperature ?? '--'}°C</span>
      </div>
      <div class="status-row">
        <span class="status-label">风速</span>
        <span class="status-value">${fanText}</span>
      </div>
      <div class="status-row">
        <span class="status-label">风向</span>
        <span class="status-value">${swingText}</span>
      </div>
      <div class="update-time">更新: ${formatTime(device.lastUpdateTime)}</div>
    `;
  },
  renderActions(device) {
    const disabled = !device.online;
    const state = device.state || {};

    const currentMode  = state.mode || AC_CAPS.modes[0];
    const currentTemp  = state.temperature || 26;
    const currentFan   = state.fanSpeed || AC_CAPS.fanSpeeds[0];
    const currentSwing = state.swing || AC_CAPS.swings[0];
    const powerOn = state.power;

    // 模式按钮
    const modeIcons = { cool:'❄️', heat:'🔥', dehumidify:'💧', fan:'🌀', auto:'🤖' };
    const modeButtons = AC_CAPS.modes.map(m => {
      const active = currentMode === m ? 'btn-primary' : 'btn-outline';
      const icon = modeIcons[m] || '';
      return `<button class="btn btn-sm ${active}" ${disabled ? 'disabled' : ''}
        onclick="onAcControl('${device.deviceId}',{mode:'${m}'})">${icon} ${AC_CAPS.modeMap[m]}</button>`;
    }).join('');

    // 风速按钮
    const fanButtons = AC_CAPS.fanSpeeds.map(f => {
      const active = currentFan === f ? 'btn-primary' : 'btn-outline';
      return `<button class="btn btn-sm ${active}" ${disabled ? 'disabled' : ''}
        onclick="onAcControl('${device.deviceId}',{fanSpeed:'${f}'})">${AC_CAPS.fanMap[f]}</button>`;
    }).join('');

    // 风向按钮
    const swingButtons = AC_CAPS.swings.map(s => {
      const active = currentSwing === s ? 'btn-primary' : 'btn-outline';
      return `<button class="btn btn-sm ${active}" ${disabled ? 'disabled' : ''}
        onclick="onAcControl('${device.deviceId}',{swing:'${s}'})">${AC_CAPS.swingMap[s]}</button>`;
    }).join('');

    return `
      <div class="ac-controls">
        <!-- 电源 -->
        <button class="btn ${powerOn ? 'btn-warning' : 'btn-primary'}" ${disabled ? 'disabled' : ''}
                onclick="onDeviceAction('${device.deviceId}', 'set_ac', {power:${powerOn ? 0 : 1}})">
          ${powerOn ? '⏻ 关机' : '⏻ 开机'}
        </button>

        <!-- 模式选择 -->
        <div class="ac-mode-row">
          ${modeButtons}
        </div>

        <!-- 温度调节 -->
        <div class="ac-temp-row">
          <span class="ac-temp-label">温度</span>
          <button class="btn btn-sm btn-outline" ${disabled ? 'disabled' : ''}
                  onclick="onAcControl('${device.deviceId}', {temperature:${currentTemp - 1}})">◀</button>
          <span class="ac-temp-value">${currentTemp}°C</span>
          <button class="btn btn-sm btn-outline" ${disabled ? 'disabled' : ''}
                  onclick="onAcControl('${device.deviceId}', {temperature:${currentTemp + 1}})">▶</button>
        </div>

        <!-- 风速选择 -->
        <div class="ac-fan-row">
          ${fanButtons}
        </div>

        <!-- 风向选择 -->
        <div class="ac-swing-row">
          ${swingButtons}
        </div>
      </div>
    `;
  },
});

// --- 未知设备（兜底） ---
DeviceRegistry.register('unknown', {
  icon: '📦',
  iconClass: '',
  renderState(device) {
    return `<p style="color:var(--color-text-secondary);font-size:13px;">设备类型: ${device.deviceType}</p>`;
  },
  renderActions() { return ''; },
});

// ==================== 设备管理 ====================

const DeviceManager = {
  devices: new Map(),

  /**
   * 批量更新设备（来自初始同步或全量拉取）
   */
  setAll(list) {
    this.devices.clear();
    for (const d of list) {
      this.devices.set(d.deviceId, d);
    }
    this.render();
  },

  /**
   * 更新单个设备
   */
  update(deviceId, partial) {
    const existing = this.devices.get(deviceId);
    if (existing) {
      Object.assign(existing, partial);
    } else {
      this.devices.set(deviceId, partial);
    }
    this.render();
  },

  /**
   * 获取设备
   */
  get(deviceId) {
    return this.devices.get(deviceId);
  },

  /**
   * 获取所有设备列表
   */
  getAll() {
    return [...this.devices.values()];
  },

  /**
   * 重新渲染所有设备卡片
   */
  render() {
    const grid = document.getElementById('deviceGrid');
    const emptyState = document.getElementById('emptyState');
    const devices = this.getAll();

    // 移除旧卡片（保留空状态元素）
    grid.querySelectorAll('.device-card').forEach(el => el.remove());

    if (devices.length === 0) {
      emptyState.style.display = '';
    } else {
      emptyState.style.display = 'none';
      for (const device of devices) {
        grid.appendChild(renderDeviceCard(device));
      }
    }

    // 更新统计
    updateStats(devices);
  },
};

// ==================== 渲染函数 ====================

/**
 * 渲染设备卡片
 */
function renderDeviceCard(device) {
  const renderer = DeviceRegistry.get(device.deviceType);
  const onlineClass = device.online ? 'online' : 'offline';
  const onlineText  = device.online ? '在线' : '离线';

  const card = document.createElement('div');
  card.className = `device-card ${device.online ? '' : 'offline'}`;
  card.setAttribute('data-device-id', device.deviceId);

  card.innerHTML = `
    <div class="device-card-header">
      <div class="device-card-title">
        <div class="device-icon ${renderer.iconClass}">${renderer.icon}</div>
        <div>
          <div class="device-name">${device.deviceType === 'door' ? '智能门锁' : device.deviceType}</div>
          <div class="device-id">${device.deviceId}</div>
        </div>
      </div>
      <span class="online-badge ${onlineClass}">${onlineText}</span>
    </div>
    <div class="device-card-body">
      ${renderer.renderState(device)}
    </div>
    <div class="device-card-actions">
      ${renderer.renderActions(device)}
    </div>
  `;

  return card;
}

/**
 * 更新统计数字
 */
function updateStats(devices) {
  const total = devices.length;
  const online = devices.filter(d => d.online).length;
  const offline = total - online;

  document.getElementById('statTotal').textContent = total;
  document.getElementById('statOnline').textContent = online;
  document.getElementById('statOffline').textContent = offline;
}

// ==================== WebSocket 连接 ====================

let ws = null;
let wsReconnectTimer = null;

function connectWebSocket() {
  if (ws && ws.readyState === WebSocket.OPEN) return;

  console.log('[WS] 连接中:', CONFIG.wsUrl);
  ws = new WebSocket(CONFIG.wsUrl);

  ws.onopen = () => {
    console.log('[WS] 已连接');
    setConnectionStatus(true);

    if (wsReconnectTimer) {
      clearTimeout(wsReconnectTimer);
      wsReconnectTimer = null;
    }
  };

  ws.onmessage = (event) => {
    try {
      const msg = JSON.parse(event.data);
      handleWSMessage(msg);
    } catch (e) {
      console.warn('[WS] 消息解析失败:', e.message);
    }
  };

  ws.onclose = () => {
    console.log('[WS] 连接断开');
    setConnectionStatus(false);
    scheduleReconnect();
  };

  ws.onerror = (err) => {
    console.error('[WS] 连接错误');
    setConnectionStatus(false);
  };
}

function scheduleReconnect() {
  if (wsReconnectTimer) return;
  console.log(`[WS] ${CONFIG.wsReconnectInterval / 1000}s 后重连...`);
  wsReconnectTimer = setTimeout(() => {
    wsReconnectTimer = null;
    connectWebSocket();
  }, CONFIG.wsReconnectInterval);
}

/**
 * 处理 WebSocket 消息
 */
function handleWSMessage(msg) {
  switch (msg.eventType) {
    case 'INITIAL_SYNC':
      // 初始全量同步
      if (msg.data && msg.data.devices) {
        DeviceManager.setAll(msg.data.devices);
        console.log('[WS] 初始同步完成, 设备数:', msg.data.devices.length);
      }
      break;

    case 'DEVICE_STATE_CHANGED':
      // 设备状态变更
      if (msg.data && msg.data.deviceId) {
        const update = {
          state: msg.data.state,
          lastUpdateTime: msg.data.updateTime,
        };
        DeviceManager.update(msg.data.deviceId, update);
      }
      break;

    case 'DEVICE_STATUS_CHANGED':
      // 设备上下线
      if (msg.data && msg.data.deviceId) {
        const statusUpdate = {
          online: msg.data.online,
          lastUpdateTime: msg.data.updateTime,
        };
        DeviceManager.update(msg.data.deviceId, statusUpdate);
        const text = msg.data.online ? '上线' : '离线';
        toast.info(`${msg.data.deviceId} ${text}`);
      }
      break;

    default:
      console.log('[WS] 未知事件:', msg.eventType);
  }
}

/**
 * 更新连接状态指示器
 */
function setConnectionStatus(connected) {
  const dot = document.querySelector('.status-dot');
  const text = document.getElementById('statusText');

  if (connected) {
    dot.className = 'status-dot online';
    text.textContent = '已连接';
  } else {
    dot.className = 'status-dot offline';
    text.textContent = '未连接';
  }
}

// ==================== HTTP API 调用 ====================

/**
 * 下发设备控制指令
 */
async function sendDeviceAction(deviceId, action, params) {
  const response = await fetch(`${CONFIG.apiBase}/api/v1/devices/${deviceId}/action`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ action, params }),
  });

  const result = await response.json();

  if (result.code === 200) {
    toast.success(result.message || '操作成功');
    return result.data;
  } else {
    throw new Error(result.message || '操作失败');
  }
}

/**
 * 全局暴露的设备操作函数（供 onclick 调用）
 */
function onDeviceAction(deviceId, action, params) {
  const btn = document.activeElement;
  if (btn) {
    btn.disabled = true;
    setTimeout(() => { btn.disabled = false; }, 2000);
  }

  sendDeviceAction(deviceId, action, params)
    .catch(err => {
      toast.error(err.message || '操作失败');
    });
}

/**
 * 配置温湿度传感器上报间隔
 */
function onConfigReportInterval(deviceId) {
  const current = prompt('请输入上报间隔（秒），范围 2~3600：', '10');
  if (current === null) return; // 用户取消

  const interval = parseInt(current, 10);
  if (isNaN(interval) || interval < 2 || interval > 3600) {
    toast.warning('上报间隔必须在 2~3600 秒之间');
    return;
  }

  const btn = document.activeElement;
  if (btn) {
    btn.disabled = true;
    setTimeout(() => { btn.disabled = false; }, 3000);
  }

  sendDeviceAction(deviceId, 'set_temprh', { reportInterval: interval })
    .then(() => {
      toast.success(`上报间隔已设置为 ${interval} 秒`);
    })
    .catch(err => {
      toast.error(err.message || '配置失败');
    });
}

/**
 * 空调控制快捷函数（模式/温度/风速）
 */
function onAcControl(deviceId, params) {
  // 温度边界保护
  if (params.temperature !== undefined) {
    if (params.temperature < AC_CAPS.tempMin) params.temperature = AC_CAPS.tempMin;
    if (params.temperature > AC_CAPS.tempMax) params.temperature = AC_CAPS.tempMax;
  }

  sendDeviceAction(deviceId, 'set_ac', params)
    .catch(err => {
      toast.error(err.message || '操作失败');
    });
}

// ==================== 工具函数 ====================

/**
 * 格式化时间戳
 */
function formatTime(timestamp) {
  if (!timestamp) return '--';
  const date = new Date(timestamp);
  const now = new Date();
  const diff = now - date;

  if (diff < 60000) return '刚刚';
  if (diff < 3600000) return `${Math.floor(diff / 60000)} 分钟前`;
  if (diff < 86400000) return `${Math.floor(diff / 3600000)} 小时前`;

  const hh = String(date.getHours()).padStart(2, '0');
  const mm = String(date.getMinutes()).padStart(2, '0');
  const ss = String(date.getSeconds()).padStart(2, '0');
  return `${hh}:${mm}:${ss}`;
}

// ==================== 初始化 ====================

function init() {
  console.log('智能家居控制面板 v1.0');
  console.log('API 地址:', CONFIG.apiBase);
  console.log('WS 地址:', CONFIG.wsUrl);

  // 首先通过 HTTP 拉取设备列表（初始数据）
  fetch(`${CONFIG.apiBase}/api/v1/devices`)
    .then(res => res.json())
    .then(data => {
      if (data.code === 200 && data.data && data.data.list) {
        DeviceManager.setAll(data.data.list);
        console.log('[HTTP] 设备列表加载完成, 共', data.data.total, '台');
      }
    })
    .catch(err => {
      console.warn('[HTTP] 设备列表加载失败:', err.message);
    })
    .finally(() => {
      // 建立 WebSocket 长连接
      connectWebSocket();
    });
}

// 启动应用
document.addEventListener('DOMContentLoaded', init);
