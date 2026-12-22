const { test, after, beforeEach } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const os = require('node:os');
const { randomBytes } = require('node:crypto');
const request = require('supertest');

const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'smarthome-test-'));
process.env.GATEWAY_DATA_DIR = dir;
const gateway = require('../server');
const { app, deviceCache, deviceKeys, deletedDevices, receiveMessage, aesEncrypt } = gateway;
const client = request(app);
const id = 'light_test';
const url = '/api/v1/devices/' + id;
const register = body => client.post('/api/v1/devices/register').send(body);
const record = () => ({ deviceId: id, deviceType: 'light', aesKey: randomBytes(32).toString('base64') });
const snapshot = () => fs.readFileSync(path.join(dir, 'registry.json'), 'utf8');
beforeEach(() => {
  deviceCache.clear();
  deviceKeys.clear();
  deletedDevices.clear();
});
after(() => fs.rmSync(dir, { recursive: true, force: true }));

test('invalid registration leaves no record or usable key', async () => {
  for (const aesKey of ['', 'broken', Buffer.alloc(32).toString('base64'), record().aesKey + '!']) {
    await register({ ...record(), aesKey }).expect(400);
  }
  await register({ ...record(), deviceId: 'invalid/id' }).expect(400);
  assert.equal(deviceCache.size, 0);
  assert.throws(() => aesEncrypt({}, id));
  await client.post(url + '/action').send({ action: 'set_power' }).expect(404);
});

test('failed update preserves registration, re-registration rotates key', async () => {
  const original = record();
  await register(original).expect(201);
  const saved = snapshot();
  await register({ ...record(), aesKey: 'invalid' }).expect(400);
  assert.equal(snapshot(), saved);
  assert.equal(deviceKeys.get(id).toString('base64'), original.aesKey);
  const next = record();
  await register(next).expect(201);
  assert.equal(deviceKeys.get(id).toString('base64'), next.aesKey);
  assert.equal(deviceCache.size, 1);
  await client.post(url + '/action').send({ action: 'set_power' }).expect(503);
});

test('write failure rolls back in-memory registration', async () => {
  process.env.GATEWAY_DATA_DIR = path.join(dir, 'not-a-directory');
  fs.writeFileSync(process.env.GATEWAY_DATA_DIR, '');
  try {
    await register(record()).expect(503);
    assert.equal(deviceCache.size, 0);
    assert.equal(deviceKeys.size, 0);
  } finally {
    process.env.GATEWAY_DATA_DIR = dir;
  }
});

test('deletion survives reload and invalid registration, restore cannot revive a key', async () => {
  await register(record()).expect(201);
  await client.delete(url).expect(200);
  deletedDevices.clear();
  gateway.loadPersistedData();
  await register({ ...record(), aesKey: 'invalid' }).expect(400);
  assert.equal(deletedDevices.has(id), true);
  await client.post(url + '/restore').expect(200);
  assert.equal(deviceKeys.has(id), false);
  await client.post(url + '/restore').expect(404);
  await register(record()).expect(201);
});

test('only authenticated state and status change the cache', async () => {
  await register(record()).expect(201);
  const topic = 'smarthome/device/' + id;
  const deliver = (suffix, body) => receiveMessage(topic + suffix, Buffer.from(JSON.stringify(body)));
  deliver('/status', { status: 'online' });
  const encrypted = aesEncrypt({ state: { power_state: 1 } }, id);
  deliver('/state', { ...encrypted, authTag: '00' });
  assert.equal(deviceCache.get(id).online, false);
  deliver('/state', encrypted);
  assert.equal(deviceCache.get(id).state.powerState, 1);
  deliver('/status', aesEncrypt({ status: 'offline' }, id));
  assert.equal(deviceCache.get(id).online, false);
});

test('cross-origin browser requests are refused', async () => {
  await client.get('/api/v1/devices').set('Origin', 'https://other.invalid').expect(403);
});
