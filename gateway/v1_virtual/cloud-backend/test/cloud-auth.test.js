/**
 * cloud-backend Token 中继服务 单元测试
 * ================================================
 * 覆盖：IAM Token 获取、缓存、错误处理、projectId 检测
 */

const { describe, it, beforeEach } = require('node:test');
const assert = require('node:assert');
const { EventEmitter } = require('events');
const supertest = require('supertest');
const relayToken = require('node:crypto').randomBytes(32).toString('hex');
function authenticated(server) {
  server.CONFIG.relayToken = relayToken;
  return supertest(server.app).get('/api/v1/cloud/auth').set('Authorization', 'Bearer ' + relayToken);
}

// ==================== Mock HTTP 请求构造 ====================

/**
 * 创建一个模拟的 httpRequest 函数，返回一个可控的 ClientRequest。
 *
 * handler 签名: (options) => MockResponse | null
 * 如果 handler 返回 MockResponse，则用它调用 callback。
 * 如果 handler 返回 null，则不调用 callback（由调用方手动触发事件）。
 */
function mockHttpRequest(handler) {
  return (options, callback) => {
    const res = handler(options);
    const req = new EventEmitter();
    req.write = () => {};
    req.end = () => {
      if (res) {
        callback(res);
        // Emit data events AFTER callback so listeners are registered
        if (res._body !== undefined) {
          res.emit('data', res._body);
        }
        res.emit('end');
      }
    };
    return req;
  };
}

/**
 * 创建一个成功（201）的 MockResponse，包含完整的 IAM 响应数据。
 */
function mockIamSuccess(token, projectId, expiresAt) {
  const headers = { 'x-subject-token': token };
  const body = JSON.stringify({
    token: {
      expires_at: expiresAt || '2099-12-31T23:59:59.000000Z',
      project: projectId ? { id: projectId } : undefined,
    },
  });

  const res = new EventEmitter();
  res.statusCode = 201;
  res.headers = headers;
  res._body = body;
  return res;
}

/**
 * 创建一个错误 MockResponse（非 201）。
 */
function mockIamError(statusCode) {
  const res = new EventEmitter();
  res.statusCode = statusCode;
  res.headers = {};
  setImmediate(() => {
    res.emit('data', JSON.stringify({ error: { code: statusCode, message: 'test error' } }));
    res.emit('end');
  });
  return res;
}

/**
 * 创建一个触发 timeout 的 mock request。
 * 不调用 callback，改为让 req 触发 timeout。
 */
function mockHttpRequestTimeout(handler) {
  return (options, callback) => {
    const res = handler(options);
    const req = new EventEmitter();
    req.destroy = () => {};
    req.write = () => {};
    req.end = () => {
      if (res) {
        setImmediate(() => callback(res));
      }
      setImmediate(() => req.emit('timeout'));
    };
    return req;
  };
}

/**
 * 创建一个触发 error 的 mock request。
 */
function mockHttpRequestError(errorMessage) {
  return (options, callback) => {
    const req = new EventEmitter();
    req.destroy = () => {};
    req.write = () => {};
    req.end = () => {
      process.nextTick(() => req.emit('error', new Error(errorMessage)));
    };
    return req;
  };
}

// ==================== 测试套件 ====================

describe('cloud-backend server', () => {

  describe('CONFIG 默认值', () => {
    let server;
    beforeEach(() => {
      delete require.cache[require.resolve('../server')];
      server = require('../server');
    });

    it('httpsPort 默认为 8443', () => {
      assert.strictEqual(server.CONFIG.httpsPort, 8443);
    });

    it('iamEndpoint 默认使用 cn-north-4', () => {
      assert.ok(server.CONFIG.iamEndpoint.includes('cn-north-4'));
    });

    it('tokenCache 初始为空', () => {
      assert.strictEqual(server.tokenCache.accessToken, null);
      assert.strictEqual(server.tokenCache.expiresAt, 0);
      assert.strictEqual(server.tokenCache.projectId, null);
    });
  });

  describe('CONFIG 环境变量覆盖', () => {
    it('httpsPort 可被 HTTPS_PORT 环境变量覆盖', () => {
      process.env.HTTPS_PORT = '9999';
      delete require.cache[require.resolve('../server')];
      const server = require('../server');
      assert.strictEqual(server.CONFIG.httpsPort, 9999);
      delete process.env.HTTPS_PORT;
    });
  });
});

describe('GET /api/v1/cloud/auth', () => {
  let server;

  function loadServer() {
    delete require.cache[require.resolve('../server')];
    server = require('../server');
    // 确保 IAM 凭证已配置
    server.CONFIG.iamUsername = 'test-user';
    server.CONFIG.iamPassword = 'test-pass';
    server.CONFIG.iamDomainName = 'test-domain';
    server.CONFIG.iamEndpoint = 'https://iam.test.example.com';
    server.CONFIG.iamProjectId = '';
    // 重置缓存
    server.tokenCache = { accessToken: null, expiresAt: 0, projectId: null };
  }

  beforeEach(() => {
    loadServer();
  });

  it('返回 503 当 IAM 凭证未配置时', async () => {
    server.CONFIG.iamUsername = '';
    const res = await authenticated(server);
    assert.strictEqual(res.status, 503);
    assert.strictEqual(res.body.code, 503);
    assert.ok(res.body.message.includes('IAM 凭证未配置'));
    assert.strictEqual(res.body.data, null);
  });

  it('成功获取 Token → 200', async () => {
    server.CONFIG._httpRequest = mockHttpRequest(() =>
      mockIamSuccess('fake-token-abc123', 'project-auto-123')
    );

    const res = await authenticated(server);
    assert.strictEqual(res.status, 200);
    assert.strictEqual(res.body.code, 200);
    assert.strictEqual(res.body.data.accessToken, 'fake-token-abc123');
    assert.strictEqual(res.body.data.expiresIn, 86400);
    assert.strictEqual(res.body.data.projectId, 'project-auto-123');
    assert.ok(res.body.data.endpoint.includes('iotda'));
  });

  it('缓存命中 —— 第二次请求不调用 IAM', async () => {
    let callCount = 0;
    server.CONFIG._httpRequest = mockHttpRequest(() => {
      callCount++;
      return mockIamSuccess('token-' + callCount, 'p1');
    });

    const res1 = await authenticated(server);
    assert.strictEqual(res1.body.data.accessToken, 'token-1');
    assert.strictEqual(callCount, 1);

    const res2 = await authenticated(server);
    assert.strictEqual(res2.body.data.accessToken, 'token-1');
    assert.strictEqual(callCount, 1);
  });

  it('缓存过期后刷新 Token', async () => {
    let callCount = 0;
    server.CONFIG._httpRequest = mockHttpRequest(() => {
      callCount++;
      return mockIamSuccess('refreshed-' + callCount, 'p1');
    });

    server.tokenCache = {
      accessToken: 'old-cached-token',
      expiresAt: Date.now() - 1000,
      projectId: 'p-old',
    };

    const res = await authenticated(server);
    assert.strictEqual(callCount, 1);
    assert.notStrictEqual(res.body.data.accessToken, 'old-cached-token');
    assert.ok(res.body.data.accessToken.startsWith('refreshed-'));
  });

  it('IAM 返回 401 → 500', async () => {
    server.CONFIG._httpRequest = mockHttpRequest(() => mockIamError(401));

    const res = await authenticated(server);
    assert.strictEqual(res.status, 500);
    assert.strictEqual(res.body.code, 500);
  });

  it('IAM 超时 → 500', async () => {
    server.CONFIG._httpRequest = mockHttpRequestTimeout(() => null);

    const res = await authenticated(server);
    assert.strictEqual(res.status, 500);
  });

  it('网络错误 → 500', async () => {
    server.CONFIG._httpRequest = mockHttpRequestError('ECONNREFUSED');

    const res = await authenticated(server);
    assert.strictEqual(res.status, 500);
  });

  it('projectId 优先使用自动检测值', async () => {
    server.CONFIG.iamProjectId = 'env-project-id';
    server.CONFIG._httpRequest = mockHttpRequest(() =>
      mockIamSuccess('tk', 'auto-detected-id')
    );

    const res = await authenticated(server);
    assert.strictEqual(res.body.data.projectId, 'auto-detected-id');
  });

  it('projectId 回退到环境变量当 IAM 无 project 时', async () => {
    server.CONFIG.iamProjectId = 'fallback-env-id';
    server.CONFIG._httpRequest = mockHttpRequest(() =>
      mockIamSuccess('tk', null) // 不传 projectId → 使用无 project 的 body
    );

    const res = await authenticated(server);
    assert.strictEqual(res.body.data.projectId, 'fallback-env-id');
  });

  it('404 兜底路由', async () => {
    const res = await supertest(server.app).get('/nonexistent');
    assert.strictEqual(res.status, 404);
    assert.strictEqual(res.body.code, 404);
  });

  it('响应包含全局包装字段', async () => {
    server.CONFIG._httpRequest = mockHttpRequest(() =>
      mockIamSuccess('tk', 'p1')
    );

    const res = await authenticated(server);
    assert.ok('code' in res.body);
    assert.ok('message' in res.body);
    assert.ok('timestamp' in res.body);
    assert.ok('data' in res.body);
  });

  it('IAM 返回成功但无 X-Subject-Token → 500', async () => {
    server.CONFIG._httpRequest = (options, callback) => {
      const req = new EventEmitter();
      req.write = () => {};
      req.end = () => {
        const res = new EventEmitter();
        res.statusCode = 201;
        res.headers = {};
        callback(res);
        res.emit('data', JSON.stringify({ token: { expires_at: '2099-12-31T23:59:59.000000Z' } }));
        res.emit('end');
      };
      return req;
    };

    const apiRes = await authenticated(server);
    assert.strictEqual(apiRes.status, 500);
  });

  it('IAM 返回成功但 expires_at 无效 → 500', async () => {
    server.CONFIG._httpRequest = (options, callback) => {
      const req = new EventEmitter();
      req.write = () => {};
      req.end = () => {
        const res = new EventEmitter();
        res.statusCode = 201;
        res.headers = { 'x-subject-token': 'tk' };
        callback(res);
        res.emit('data', JSON.stringify({ token: { expires_at: 'not-a-date' } }));
        res.emit('end');
      };
      return req;
    };

    const apiRes = await authenticated(server);
    assert.strictEqual(apiRes.status, 500);
  });

  it('IAM 返回成功但无 expires_at 字段 → 500', async () => {
    server.CONFIG._httpRequest = (options, callback) => {
      const req = new EventEmitter();
      req.write = () => {};
      req.end = () => {
        const res = new EventEmitter();
        res.statusCode = 201;
        res.headers = { 'x-subject-token': 'tk' };
        callback(res);
        res.emit('data', JSON.stringify({ token: {} }));
        res.emit('end');
      };
      return req;
    };

    const apiRes = await authenticated(server);
    assert.strictEqual(apiRes.status, 500);
  });
});

it('中继未配置或缺少有效认证时拒绝签发令牌', async () => {
  const server = require('../server');
  server.CONFIG.relayToken = '';
  const get = () => supertest(server.app).get('/api/v1/cloud/auth');
  await get().expect(503);
  server.CONFIG.relayToken = relayToken;
  await get().expect('Cache-Control', 'no-store').expect(401);
  await get().set('Authorization', 'Bearer ' + 'x'.repeat(64)).expect(401);
});
