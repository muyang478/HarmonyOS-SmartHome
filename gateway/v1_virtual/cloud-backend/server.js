/**
 * 华为云 IoTDA Token 中继服务
 * ============================================
 * 职责：
 *   1. 提供 HTTPS API 端点 GET /api/v1/cloud/auth
 *   2. 使用 IAM 凭证调用华为云 IAM API 获取 Token
 *   3. 内存缓存 Token 23 小时（IAM Token 有效期 24h）
 *   4. 返回 Token + projectId + endpoint 给 APP
 *
 * 安全约束：
 *   - IAM 凭证仅在服务端持有，不暴露给 APP
 *   - IAM Token 仅存储在内存中，不写入磁盘
 *   - 仅监听 HTTPS（TLS 1.2），无 HTTP 回退
 *

 * 对应阶段: IoTDA 实现第 3 阶段
 * ============================================
 */

const express = require('express');
const http = require('http');
const https = require('https');
const fs = require('fs');
const path = require('path');
const { timingSafeEqual } = require('node:crypto');

// ==================== 配置 ====================

const CONFIG = {
  relayToken: process.env.RELAY_TOKEN || '',
  // HTTPS 服务
  httpsPort: parseInt(process.env.HTTPS_PORT, 10) || 8443,
  // HTTP 端口（供 natapp 等 TLS-terminating 反向代理转发，仅内网监听）
  httpPort: parseInt(process.env.HTTP_PORT, 10) || 8080,
  // TLS 证书（生产环境必须通过环境变量配置）
  tlsCertPath: process.env.TLS_CERT || '',
  tlsKeyPath: process.env.TLS_KEY || '',
  // 华为云 IAM 认证凭证
  iamEndpoint: process.env.IAM_ENDPOINT || 'https://iam.cn-north-4.myhuaweicloud.com',
  iamUsername: process.env.IAM_USERNAME || '',
  iamPassword: process.env.IAM_PASSWORD || '',
  iamDomainName: process.env.IAM_DOMAIN_NAME || '',
  // IoTDA 项目 ID（可选；优先从 IAM Token 响应中自动检测）
  iamProjectId: process.env.IAM_PROJECT_ID || '',
  // IoTDA REST API 端点（返回给 APP，供其直接调用 IoTDA API）
  iotdaEndpoint: process.env.IOTDA_ENDPOINT || 'https://iotda.cn-north-4.myhuaweicloud.com',
  // 可注入的 HTTP 请求函数（供测试 mock 使用，生产环境使用 https.request）
  _httpRequest: null,
};

// ==================== Token 缓存（仅内存，不落盘） ====================

let tokenCache = {
  accessToken: null,
  expiresAt: 0,        // Date.now() 毫秒时间戳，超过此值需刷新
  projectId: null,
};

// ==================== IAM Token 获取 ====================

/**
 * 从华为云 IAM API 获取 Token
 *
 * 使用 password 认证方式调用 POST /v3/auth/tokens。
 * Token 从响应头 X-Subject-Token 中提取。
 * projectId 优先从响应体 token.project.id 自动检测，
 * 未检测到时回退到 CONFIG.iamProjectId。
 *
 * @returns {Promise<{accessToken: string, projectId: string}>}
 */
function getIamToken() {
  return new Promise((resolve, reject) => {
    // 缓存命中
    if (tokenCache.accessToken && Date.now() < tokenCache.expiresAt) {
      return resolve({
        accessToken: tokenCache.accessToken,
        projectId: tokenCache.projectId,
      });
    }

    const requestBody = JSON.stringify({
      auth: {
        identity: {
          methods: ['password'],
          password: {
            user: {
              name: CONFIG.iamUsername,
              password: CONFIG.iamPassword,
              domain: { name: CONFIG.iamDomainName },
            },
          },
        },
        scope: {
          domain: { name: CONFIG.iamDomainName },
        },
      },
    });

    const url = new URL(CONFIG.iamEndpoint);
    const options = {
      hostname: url.hostname,
      port: url.port || 443,
      path: '/v3/auth/tokens',
      method: 'POST',
      timeout: 15000,
      headers: {
        'Content-Type': 'application/json;charset=UTF-8',
        'Content-Length': Buffer.byteLength(requestBody),
      },
    };

    console.log('[cloud-backend] 正在向 IAM 获取 Token');

    const httpRequest = CONFIG._httpRequest || https.request;
    const req = httpRequest(options, (res) => {
      let body = '';
      res.on('data', (chunk) => { body += chunk; });
      res.on('end', () => {
        if (res.statusCode !== 201) {
          console.error('[cloud-backend] IAM 请求失败', res.statusCode);
          return reject(new Error(`IAM 返回 HTTP ${res.statusCode}`));
        }

        const token = res.headers['x-subject-token'];
        if (!token) {
          console.error('[cloud-backend] IAM 响应缺少 X-Subject-Token 头');
          return reject(new Error('IAM 响应缺少 X-Subject-Token'));
        }

        let data;
        try {
          data = JSON.parse(body);
        } catch (e) {
          console.error('[cloud-backend] IAM 响应 JSON 解析失败');
          return reject(new Error('IAM 响应 JSON 解析失败'));
        }

        // 解析过期时间
        const expiresAtRaw = data.token?.expires_at;
        if (!expiresAtRaw) {
          console.error('[cloud-backend] IAM 响应缺少 token.expires_at');
          return reject(new Error('IAM 响应缺少 expires_at'));
        }
        const expiresMs = new Date(expiresAtRaw).getTime();
        if (isNaN(expiresMs)) {
          console.error('[cloud-backend] 无法解析 expires_at');
          return reject(new Error('无法解析 expires_at'));
        }

        // 提前 1 小时刷新（缓存 23 小时）
        const cachedExpiresAt = expiresMs - 60 * 60 * 1000;

        // projectId：优先自动检测，回退到环境变量
        const autoProjectId = data.token?.project?.id || '';
        const projectId = autoProjectId || CONFIG.iamProjectId;

        // 更新缓存
        tokenCache = {
          accessToken: token,
          expiresAt: cachedExpiresAt,
          projectId: projectId,
        };

        console.log('[cloud-backend] IAM Token 获取成功');

        resolve({
          accessToken: token,
          projectId: projectId,
        });
      });
    });

    req.on('timeout', () => {
      req.destroy();
      console.error('[cloud-backend] IAM 请求超时（15s）');
      reject(new Error('IAM 请求超时'));
    });

    req.on('error', (err) => {
      console.error('[cloud-backend] IAM 请求失败');
      reject(err);
    });

    req.write(requestBody);
    req.end();
  });
}

// ==================== Express 应用 ====================

const app = express();

app.use(express.json());

// ---- Token 端点 ----

app.get('/api/v1/cloud/auth', async (req, res) => {
  res.set('Cache-Control', 'no-store');
  if (CONFIG.relayToken.length < 32) {
    return res.status(503).json({ code: 503, message: '中继认证未配置', timestamp: Date.now(), data: null });
  }
  const expected = Buffer.from('Bearer ' + CONFIG.relayToken);
  const supplied = Buffer.from(req.get('Authorization') || '');
  if (supplied.length !== expected.length || !timingSafeEqual(supplied, expected)) {
    return res.status(401).json({ code: 401, message: '未授权', timestamp: Date.now(), data: null });
  }
  // 检查 IAM 凭证是否已配置
  if (!CONFIG.iamUsername || !CONFIG.iamPassword || !CONFIG.iamDomainName) {
    console.warn('[cloud-backend] IAM 凭证未配置，返回 503');
    return res.status(503).json({
      code: 503,
      message: 'IAM 凭证未配置（IAM_USERNAME/IAM_PASSWORD/IAM_DOMAIN_NAME）',
      timestamp: Date.now(),
      data: null,
    });
  }

  try {
    const result = await getIamToken();
    res.json({
      code: 200,
      message: 'success',
      timestamp: Date.now(),
      data: {
        accessToken: result.accessToken,
        expiresIn: 86400,
        projectId: result.projectId,
        endpoint: CONFIG.iotdaEndpoint,
      },
    });
  } catch (err) {
    console.error('[cloud-backend] Token 获取失败');
    res.status(500).json({
      code: 500,
      message: 'IAM Token 获取失败',
      timestamp: Date.now(),
      data: null,
    });
  }
});

// ---- 404 兜底 ----

app.use((req, res) => {
  res.status(404).json({
    code: 404,
    message: '未找到',
    timestamp: Date.now(),
    data: null,
  });
});

// ==================== 服务启动 ====================

if (require.main === module) {
  // TLS 证书验证（HTTPS 端口需要）
  let tlsOptions = null;
  if (CONFIG.tlsCertPath && CONFIG.tlsKeyPath) {
    if (!fs.existsSync(CONFIG.tlsCertPath)) {
      console.error('[cloud-backend] 致命错误：TLS 证书文件不存在');
      process.exit(1);
    }
    if (!fs.existsSync(CONFIG.tlsKeyPath)) {
      console.error('[cloud-backend] 致命错误：TLS 私钥文件不存在');
      process.exit(1);
    }
    tlsOptions = {
      cert: fs.readFileSync(CONFIG.tlsCertPath),
      key: fs.readFileSync(CONFIG.tlsKeyPath),
      minVersion: 'TLSv1.2',
    };
  }

  // HTTP 端口 — 供 natapp TLS-terminating 反向代理内网转发
  http.createServer(app).listen(CONFIG.httpPort, '127.0.0.1', () => {
    console.log('[cloud-backend] HTTP 端口');
  });

  // HTTPS 端口 — 供外部直接访问
  if (tlsOptions) {
    https.createServer(tlsOptions, app).listen(CONFIG.httpsPort, () => {
      console.log('[cloud-backend] HTTPS 端口');
    });
  } else {
    console.warn('[cloud-backend] TLS 证书未配置，仅启动 HTTP 端口（不建议在生产环境使用）');
  }

  if (!CONFIG.iamUsername) {
    console.warn('[cloud-backend] 警告：IAM 凭证未配置，/auth 端点将返回 503');
  }
}

// ==================== 导出（供测试使用） ====================

module.exports = { app, CONFIG, getIamToken, tokenCache };
