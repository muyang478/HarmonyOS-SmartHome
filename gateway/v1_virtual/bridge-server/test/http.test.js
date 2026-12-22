const { test } = require('node:test');
const assert = require('node:assert/strict');
const request = require('supertest');
const { app } = require('../server');

test('health reports an active HTTP server', async () => {
  const { body } = await request(app).get('/api/v1/health').expect(200);
  assert.equal(body.code, 200);
  assert.equal(body.message, 'ok');
});

test('dashboard is served as HTML', async () => {
  await request(app).get('/').expect('Content-Type', /html/).expect(200);
});

test('device list is available without a broker', async () => {
  const { body } = await request(app).get('/api/v1/devices').expect(200);
  assert.equal(body.code, 200);
});
