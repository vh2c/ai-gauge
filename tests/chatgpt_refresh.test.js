/**
 * Tests for ChatGPT / Codex OAuth automatic refresh in chatgpt_subscription.js.
 * Run:  node tests/chatgpt_refresh.test.js
 */
const assert = require('assert');
const fs = require('fs');
const http = require('http');
const os = require('os');
const path = require('path');
const { ChatGPTSubscriptionProvider } = require('../core/providers/chatgpt_subscription');

function makeJwt(payload) {
  const h = Buffer.from(JSON.stringify({ alg: 'RS256', typ: 'JWT' })).toString('base64url');
  const p = Buffer.from(JSON.stringify(payload)).toString('base64url');
  return `${h}.${p}.sig`;
}

function createMockServer(handler) {
  return new Promise((resolve) => {
    const server = http.createServer((req, res) => {
      let body = '';
      req.on('data', c => body += c);
      req.on('end', () => handler(req, res, body));
    });
    server.listen(0, '127.0.0.1', () => {
      const { port } = server.address();
      resolve({ server, baseUrl: `http://127.0.0.1:${port}` });
    });
  });
}

async function run() {
  const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'aigauge-chatgpt-'));
  const authPath = path.join(tmpDir, 'auth.json');
  const cachePath = path.join(tmpDir, 'chatgpt_cache.json');
  const backoffPath = path.join(tmpDir, 'chatgpt_backoff.json');

  const tests = [];
  const test = (n, f) => tests.push({ n, f });

  test('expired JWT triggers OAuth refresh, persists rotated tokens, and returns live quota', async () => {
    fs.rmSync(cachePath, { force: true });
    fs.rmSync(backoffPath, { force: true });
    const oldJwt = makeJwt({
      exp: Math.floor((Date.now() - 3600_000) / 1000),
      client_id: 'app_test_client'
    });
    const newJwt = makeJwt({
      exp: Math.floor((Date.now() + 3600_000) / 1000),
      client_id: 'app_test_client'
    });

    fs.writeFileSync(authPath, JSON.stringify({
      auth_mode: 'chatgpt',
      tokens: {
        access_token: oldJwt,
        refresh_token: 'rt_old_123',
        account_id: 'acct_test'
      },
      last_refresh: '2026-11-16T00:00:00Z'
    }, null, 2));

    let seenRefreshBody = null;
    let seenAuthHeader = null;
    const { server, baseUrl } = await createMockServer((req, res, body) => {
      if (req.method === 'POST' && req.url === '/oauth/token') {
        seenRefreshBody = JSON.parse(body);
        res.writeHead(200, { 'Content-Type': 'application/json' });
        res.end(JSON.stringify({
          access_token: newJwt,
          refresh_token: 'rt_new_456',
          id_token: 'id_new_789'
        }));
        return;
      }
      if (req.method === 'GET' && req.url === '/backend-api/wham/usage') {
        seenAuthHeader = req.headers.authorization;
        res.writeHead(200, { 'Content-Type': 'application/json' });
        res.end(JSON.stringify({
          email: 'user@example.com',
          plan_type: 'plus',
          rate_limit: {
            primary_window: { used_percent: 25, reset_after_seconds: 7200 }
          }
        }));
        return;
      }
      res.writeHead(404);
      res.end();
    });

    try {
      const provider = new ChatGPTSubscriptionProvider(null, {
        authCandidates: [authPath],
        oauthTokenUrl: `${baseUrl}/oauth/token`,
        usageUrl: `${baseUrl}/backend-api/wham/usage`,
        dedicatedCachePath: cachePath,
        backoffPath
      });
      const result = await provider.fetch();
      assert.strictEqual(seenRefreshBody.grant_type, 'refresh_token');
      assert.strictEqual(seenRefreshBody.refresh_token, 'rt_old_123');
      assert.strictEqual(seenRefreshBody.client_id, 'app_test_client');
      assert.strictEqual(seenAuthHeader, `Bearer ${newJwt}`);
      assert.strictEqual(result.account, 'user@example.com');
      assert.strictEqual(result.groups[0].buckets[0].remaining_pct, 75);
      assert.notStrictEqual(result.groups[0].buckets[0].reset_in, 'Outdated');

      const saved = JSON.parse(fs.readFileSync(authPath, 'utf8'));
      assert.strictEqual(saved.tokens.access_token, newJwt);
      assert.strictEqual(saved.tokens.refresh_token, 'rt_new_456');
      assert.strictEqual(saved.tokens.id_token, 'id_new_789');
      assert.strictEqual(saved.tokens.account_id, 'acct_test');
    } finally {
      server.close();
    }
  });

  test('401 on non-expired JWT triggers refresh and single retry', async () => {
    fs.rmSync(cachePath, { force: true });
    fs.rmSync(backoffPath, { force: true });
    const oldJwt = makeJwt({ exp: Math.floor((Date.now() + 3600_000) / 1000) });
    const newJwt = makeJwt({ exp: Math.floor((Date.now() + 7200_000) / 1000) });

    fs.writeFileSync(authPath, JSON.stringify({
      tokens: {
        access_token: oldJwt,
        refresh_token: 'rt_retry_1'
      }
    }, null, 2));

    let usageCalls = 0;
    const { server, baseUrl } = await createMockServer((req, res) => {
      if (req.method === 'POST' && req.url === '/oauth/token') {
        res.writeHead(200, { 'Content-Type': 'application/json' });
        res.end(JSON.stringify({ access_token: newJwt, refresh_token: 'rt_retry_2' }));
        return;
      }
      if (req.method === 'GET' && req.url === '/backend-api/wham/usage') {
        usageCalls++;
        if (usageCalls === 1) {
          res.writeHead(401, { 'Content-Type': 'application/json' });
          res.end(JSON.stringify({ error: { code: 'token_expired' } }));
          return;
        }
        res.writeHead(200, { 'Content-Type': 'application/json' });
        res.end(JSON.stringify({ email: 'retry@example.com', plan_type: 'pro' }));
        return;
      }
      res.writeHead(404);
      res.end();
    });

    try {
      const provider = new ChatGPTSubscriptionProvider(null, {
        authCandidates: [authPath],
        oauthTokenUrl: `${baseUrl}/oauth/token`,
        usageUrl: `${baseUrl}/backend-api/wham/usage`,
        dedicatedCachePath: cachePath,
        backoffPath
      });
      const result = await provider.fetch();
      assert.strictEqual(usageCalls, 2);
      assert.strictEqual(result.account, 'retry@example.com');
      assert.strictEqual(result.plan, 'ChatGPT Pro');
    } finally {
      server.close();
    }
  });

  test('failed OAuth refresh falls back cleanly to Outdated cache without corrupting auth.json', async () => {
    fs.rmSync(backoffPath, { force: true });
    const oldJwt = makeJwt({ exp: Math.floor((Date.now() - 3600_000) / 1000) });
    const originalAuth = JSON.stringify({
      tokens: { access_token: oldJwt, refresh_token: 'rt_revoked' }
    }, null, 2);
    fs.writeFileSync(authPath, originalAuth);
    fs.writeFileSync(cachePath, JSON.stringify({
      timestamp: Date.now() - 2 * 3600_000,
      data: { email: 'stale@example.com', plan_type: 'free' }
    }));

    const { server, baseUrl } = await createMockServer((req, res) => {
      if (req.method === 'POST' && req.url === '/oauth/token') {
        res.writeHead(401, { 'Content-Type': 'application/json' });
        res.end(JSON.stringify({ error: 'invalid_grant' }));
        return;
      }
      res.writeHead(401, { 'Content-Type': 'application/json' });
      res.end(JSON.stringify({ error: { code: 'token_expired' } }));
    });

    try {
      const provider = new ChatGPTSubscriptionProvider(null, {
        authCandidates: [authPath],
        oauthTokenUrl: `${baseUrl}/oauth/token`,
        usageUrl: `${baseUrl}/backend-api/wham/usage`,
        dedicatedCachePath: cachePath,
        backoffPath
      });
      const result = await provider.fetch();
      assert.strictEqual(result.groups[0].outdated, true);
      assert.strictEqual(result.groups[0].buckets[0].reset_in, 'Outdated');
      assert.strictEqual(fs.readFileSync(authPath, 'utf8'), originalAuth);
    } finally {
      server.close();
    }
  });

  let failed = 0;
  for (const t of tests) {
    try {
      await t.f();
      console.log('  ok   ' + t.n);
    } catch (e) {
      failed++;
      console.log('  FAIL ' + t.n + '\n       ' + e.message);
    }
  }
  fs.rmSync(tmpDir, { recursive: true, force: true });
  console.log(failed ? `\n${failed} test(s) failed` : `\nAll ${tests.length} tests passed`);
  process.exit(failed ? 1 : 0);
}

run();
