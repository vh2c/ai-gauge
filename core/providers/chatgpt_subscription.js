/**
 * ChatGPT Subscription Provider (ChatGPT Plus / Pro / Free / Team Web Session & OAuth)
 * Analogous to Claude Pro: monitors 3-hour GPT-4o window and weekly o1 limits
 * Developed by VH2C • https://vh2c.com.br
 */
const http = require('http');
const https = require('https');
const { execFileSync } = require('child_process');
const fs = require('fs');
const path = require('path');
const os = require('os');
const { markOutdated } = require('../staleness');
const { readBackoffState, recordBackoff429, clearBackoffState } = require('../last_good');

const CHATGPT_SIGNIN_HINT = 'Outdated: sign in to ChatGPT / Codex again';
const DEFAULT_CODEX_CLIENT_ID = 'app_EMoamEEZ73f0CkXaXp7hrann';
const DEFAULT_OAUTH_TOKEN_URL = 'https://auth.openai.com/oauth/token';
const DEFAULT_USAGE_URL = 'https://chatgpt.com/backend-api/wham/usage';

function extractJwtInfo(token) {
  if (!token || typeof token !== 'string') return { expMs: null, clientId: null };
  const parts = token.split('.');
  if (parts.length !== 3) return { expMs: null, clientId: null };
  try {
    const payload = JSON.parse(Buffer.from(parts[1], 'base64url').toString('utf8'));
    const expMs = (typeof payload.exp === 'number' && Number.isFinite(payload.exp))
      ? payload.exp * 1000
      : null;
    const clientId = (typeof payload.client_id === 'string' && payload.client_id)
      ? payload.client_id
      : null;
    return { expMs, clientId };
  } catch (_) {
    return { expMs: null, clientId: null };
  }
}

class ChatGPTSubscriptionProvider {
  constructor(token, opts = {}) {
    this.token = token;
    this.authCandidatesOverride = Array.isArray(opts.authCandidates) ? opts.authCandidates : null;
    this.oauthTokenUrl = opts.oauthTokenUrl || DEFAULT_OAUTH_TOKEN_URL;
    this.usageUrl = opts.usageUrl || DEFAULT_USAGE_URL;
    this.dedicatedCachePath = opts.dedicatedCachePath || path.join(os.homedir(), '.config', 'UniversalAIQuota', 'chatgpt_cache.json');
    this.backoffPath = opts.backoffPath || path.join(os.homedir(), '.config', 'UniversalAIQuota', 'chatgpt_backoff.json');
  }

  getBackoffUntil() {
    return readBackoffState(this.backoffPath).until;
  }

  setBackoff(retryAfterSeconds = 0) {
    return recordBackoff429(this.backoffPath, retryAfterSeconds);
  }

  clearBackoff() {
    clearBackoffState(this.backoffPath);
  }

  getCredentials() {
    if (this.token) {
      return { token: this.token, accountId: null, refreshToken: null, authPath: null, rawAuth: null };
    }

    // 1. Check Codex / ChatGPT local storage (~/.codex/auth.json and Windows ChatGPT data dirs)
    try {
      const home = os.homedir();
      const userProfile = process.env.USERPROFILE || home;
      const appData = process.env.APPDATA || path.join(userProfile, 'AppData', 'Roaming');
      const localApp = process.env.LOCALAPPDATA || path.join(userProfile, 'AppData', 'Local');
      const authCandidates = this.authCandidatesOverride || [
        path.join(home, '.codex', 'auth.json'),
        path.join(userProfile, '.codex', 'auth.json'),
        path.join(appData, 'ChatGPT', 'auth.json'),
        path.join(appData, 'ChatGPT', 'session.json'),
        path.join(localApp, 'ChatGPT', 'auth.json'),
        path.join(localApp, 'ChatGPT', 'session.json')
      ];
      for (const codexAuthPath of authCandidates) {
        if (codexAuthPath && fs.existsSync(codexAuthPath)) {
          try {
            const parsed = JSON.parse(fs.readFileSync(codexAuthPath, 'utf8').replace(/^\uFEFF/, ''));
            const token = parsed?.tokens?.access_token || parsed?.accessToken || parsed?.access_token;
            const accountId = parsed?.tokens?.account_id || parsed?.accountId || null;
            const refreshToken = parsed?.tokens?.refresh_token || parsed?.refresh_token || parsed?.refreshToken || null;
            if (token) {
              return { token, accountId, refreshToken, authPath: codexAuthPath, rawAuth: parsed };
            }
          } catch (_) {}
        }
      }
    } catch (_) {}

    // 2. Check environment variables
    const envToken = process.env.CHATGPT_ACCESS_TOKEN ||
                     process.env.CHATGPT_SESSION_TOKEN ||
                     process.env.OPENAI_SESSION_TOKEN;
    if (envToken) {
      return { token: envToken, accountId: null, refreshToken: null, authPath: null, rawAuth: null };
    }

    // 3. Fallback: Keychain
    const kcToken = this.getTokenFromKeychain();
    if (kcToken) {
      return { token: kcToken, accountId: null, refreshToken: null, authPath: null, rawAuth: null };
    }

    return { token: null, accountId: null, refreshToken: null, authPath: null, rawAuth: null };
  }

  getTokenFromKeychain() {
    if (process.platform !== 'darwin') return null;
    const keychainServices = ['ChatGPT-credentials', 'chatgpt-credentials', 'ChatGPT', 'Codex-credentials'];
    const username = process.env.USER || os.userInfo().username;

    for (const service of keychainServices) {
      try {
        const raw = execFileSync('security', [
          'find-generic-password',
          '-a', username,
          '-w',
          '-s', service
        ], { encoding: 'utf-8', timeout: 3000, stdio: ['ignore', 'pipe', 'ignore'] }).trim();
        if (raw) {
          try {
            const parsed = JSON.parse(raw);
            const token = parsed?.accessToken || parsed?.access_token || parsed?.sessionToken || parsed?.token;
            if (token) return token;
          } catch (_) {
            if (raw.startsWith('ey') || raw.length > 20) return raw;
          }
        }
      } catch (_) {}
    }
    return null;
  }

  formatResetRemaining(targetTime) {
    if (!targetTime) return null;
    let target = 0;
    if (typeof targetTime === 'number') {
      target = targetTime > 1e11 ? targetTime : targetTime * 1000;
    } else {
      target = new Date(targetTime).getTime();
    }
    const now = Date.now();
    const diffMs = target - now;
    if (diffMs <= 0) return 'Now';
    const diffMins = Math.floor(diffMs / 60000);
    const days = Math.floor(diffMins / (24 * 60));
    const hours = Math.floor((diffMins % (24 * 60)) / 60);
    const mins = diffMins % 60;
    if (days > 0) return `${days}d ${hours}h`;
    if (hours > 0) return `${hours}h ${mins}m`;
    return `${mins}m`;
  }

  calcRemainingPct(util, usedPct) {
    if (usedPct !== undefined && usedPct !== null) {
      const u = Number(usedPct);
      return Math.round(Math.max(0, Math.min(100, 100.0 - u)));
    }
    if (util !== undefined && util !== null) {
      const u = Number(util);
      if (u > 1.0) {
        return Math.round(Math.max(0, Math.min(100, 100.0 - u)));
      }
      return Math.round(Math.max(0, Math.min(100, (1.0 - u) * 100.0)));
    }
    return 100;
  }

  buildPayload(data, isCache = false) {
    const planType = (data.plan_type || 'plus').toLowerCase();
    const planTitle = planType === 'free' ? 'ChatGPT Free' :
                      (planType === 'pro' ? 'ChatGPT Pro' : 'ChatGPT Plus');
    const accountEmail = data.email || data.account_email || 'ChatGPT';

    const pw = data.rate_limit?.primary_window;
    const gpt4oUsage = data.usage?.['gpt-4o'] || data.model_usage?.['gpt-4o'] || data.gpt_4o;
    const o1Usage = data.usage?.['o1'] || data.model_usage?.['o1'] || data.o1;

    let rem4o = 100;
    let reset4o = '3h';
    let reset4oIso = null;
    if (gpt4oUsage) {
      rem4o = this.calcRemainingPct(gpt4oUsage.utilization, gpt4oUsage.used_percent);
      reset4oIso = gpt4oUsage.resets_at || null;
      reset4o = this.formatResetRemaining(reset4oIso) || '3h';
    } else if (pw) {
      rem4o = this.calcRemainingPct(null, pw.used_percent);
      reset4oIso = pw.reset_at || null;
      reset4o = this.formatResetRemaining(reset4oIso) || (pw.reset_after_seconds ? `${Math.round(pw.reset_after_seconds / 3600)}h` : '3h');
    }

    let remO1 = 100;
    let resetO1 = '7d';
    let resetO1Iso = null;
    if (o1Usage) {
      remO1 = this.calcRemainingPct(o1Usage.utilization, o1Usage.used_percent);
      resetO1Iso = o1Usage.resets_at || null;
      resetO1 = this.formatResetRemaining(resetO1Iso) || '7d';
    } else if (data.rate_limit?.secondary_window) {
      const sw = data.rate_limit.secondary_window;
      remO1 = this.calcRemainingPct(null, sw.used_percent);
      resetO1Iso = sw.reset_at || null;
      resetO1 = this.formatResetRemaining(resetO1Iso) || '7d';
    }

    return {
      provider: 'chatgpt_subscription',
      account: accountEmail + (isCache ? ' (Cache)' : ''),
      plan: planTitle,
      mode: 'web_session',
      groups: [
        {
          name: 'ChatGPT',
          description: isCache ? 'ChatGPT subscription usage limits (local cache)' : 'ChatGPT subscription usage limits',
          provider: 'ChatGPT',
          buckets: [
            {
              id: 'chatgpt-4o-3h',
              name: 'GPT-4o (3h)',
              remaining_pct: rem4o,
              reset_in: reset4o,
              reset_time: reset4oIso,
              detail: planType === 'free' ? `Active quota (${rem4o}% available)` : `3h window (${rem4o}% available)`
            },
            {
              id: 'chatgpt-o1-weekly',
              name: 'o1 Reasoning (Weekly)',
              remaining_pct: remO1,
              reset_in: resetO1,
              reset_time: resetO1Iso,
              detail: `Weekly o1 quota (${remO1}% available)`
            }
          ]
        }
      ]
    };
  }

  refreshOAuthToken(creds) {
    if (!creds || !creds.refreshToken || !creds.authPath) {
      return Promise.resolve(null);
    }
    const { clientId } = extractJwtInfo(creds.token);
    const payload = JSON.stringify({
      grant_type: 'refresh_token',
      refresh_token: creds.refreshToken,
      client_id: clientId || DEFAULT_CODEX_CLIENT_ID
    });

    return new Promise((resolve) => {
      let parsedUrl;
      try {
        parsedUrl = new URL(this.oauthTokenUrl);
      } catch (_) {
        resolve(null);
        return;
      }
      const lib = parsedUrl.protocol === 'http:' ? http : https;
      const options = {
        hostname: parsedUrl.hostname,
        port: parsedUrl.port || (parsedUrl.protocol === 'http:' ? 80 : 443),
        path: `${parsedUrl.pathname}${parsedUrl.search}`,
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          'Content-Length': Buffer.byteLength(payload),
          'Accept': 'application/json'
        },
        timeout: 6000
      };

      const req = lib.request(options, (res) => {
        let body = '';
        res.on('data', chunk => body += chunk);
        res.on('end', () => {
          if (res.statusCode !== 200) {
            resolve(null);
            return;
          }
          try {
            const resp = JSON.parse(body);
            if (!resp || !resp.access_token) {
              resolve(null);
              return;
            }
            const nextAuth = JSON.parse(JSON.stringify(creds.rawAuth || {}));
            if (nextAuth.tokens && typeof nextAuth.tokens === 'object') {
              nextAuth.tokens.access_token = resp.access_token;
              if (resp.id_token) nextAuth.tokens.id_token = resp.id_token;
              if (resp.refresh_token) nextAuth.tokens.refresh_token = resp.refresh_token;
            } else {
              nextAuth.access_token = resp.access_token;
              if (resp.refresh_token) nextAuth.refresh_token = resp.refresh_token;
            }
            nextAuth.last_refresh = new Date().toISOString();

            const tmpPath = `${creds.authPath}.tmp-${process.pid}`;
            try {
              fs.writeFileSync(tmpPath, JSON.stringify(nextAuth, null, 2) + '\n', { encoding: 'utf8', mode: 0o600 });
              fs.renameSync(tmpPath, creds.authPath);
            } catch (_) {
              try { fs.rmSync(tmpPath, { force: true }); } catch (_) {}
            }

            resolve({
              token: resp.access_token,
              accountId: creds.accountId || nextAuth?.tokens?.account_id || nextAuth?.accountId || null
            });
          } catch (_) {
            resolve(null);
          }
        });
      });

      req.on('error', () => resolve(null));
      req.on('timeout', () => {
        req.destroy();
        resolve(null);
      });
      req.write(payload);
      req.end();
    });
  }

  requestUsage(token, accountId) {
    return new Promise((resolve) => {
      let parsedUrl;
      try {
        parsedUrl = new URL(this.usageUrl);
      } catch (_) {
        resolve({ statusCode: 0, headers: {}, body: '' });
        return;
      }
      const lib = parsedUrl.protocol === 'http:' ? http : https;
      const headers = {
        'Content-Type': 'application/json',
        'Authorization': `Bearer ${token}`,
        'User-Agent': 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36',
        'Accept': 'application/json'
      };

      if (accountId) {
        headers['ChatGPT-Account-ID'] = accountId;
      }

      const options = {
        hostname: parsedUrl.hostname,
        port: parsedUrl.port || (parsedUrl.protocol === 'http:' ? 80 : 443),
        path: `${parsedUrl.pathname}${parsedUrl.search}`,
        method: 'GET',
        headers,
        timeout: 4500
      };

      const req = lib.request(options, (res) => {
        let body = '';
        res.on('data', chunk => body += chunk);
        res.on('end', () => {
          resolve({ statusCode: res.statusCode || 0, headers: res.headers || {}, body });
        });
      });

      req.on('error', () => resolve({ statusCode: 0, headers: {}, body: '' }));
      req.on('timeout', () => {
        req.destroy();
        resolve({ statusCode: 0, headers: {}, body: '' });
      });
      req.end();
    });
  }

  async fetch() {
    // Check if we have a fresh cache (< 45s) to reduce polling overhead
    try {
      if (fs.existsSync(this.dedicatedCachePath)) {
        const cached = JSON.parse(fs.readFileSync(this.dedicatedCachePath, 'utf8').replace(/^\uFEFF/, ''));
        if (cached?.timestamp && (Date.now() - cached.timestamp < 45000) && cached.data) {
          return this.buildPayload(cached.data, false);
        }
      }
    } catch (_) {}

    if (Date.now() < this.getBackoffUntil()) {
      return this.fetchFromCache();
    }

    const creds = this.getCredentials();

    if (!creds.token) {
      return this.fetchFromCache();
    }

    let activeToken = creds.token;
    let activeAccountId = creds.accountId;
    let refreshed = false;

    if (creds.refreshToken && creds.authPath) {
      const { expMs } = extractJwtInfo(activeToken);
      if (expMs !== null && Date.now() >= (expMs - 60000)) {
        const nextCreds = await this.refreshOAuthToken(creds);
        refreshed = true;
        if (nextCreds && nextCreds.token) {
          activeToken = nextCreds.token;
          activeAccountId = nextCreds.accountId;
        }
      }
    }

    let res = await this.requestUsage(activeToken, activeAccountId);

    if (res.statusCode === 401 && !refreshed && creds.refreshToken && creds.authPath) {
      const nextCreds = await this.refreshOAuthToken(creds);
      if (nextCreds && nextCreds.token) {
        activeToken = nextCreds.token;
        activeAccountId = nextCreds.accountId;
        res = await this.requestUsage(activeToken, activeAccountId);
      }
    }

    if (res.statusCode === 429) {
      const retryAfter = Number(res.headers && res.headers['retry-after']) || 0;
      this.setBackoff(retryAfter);
    }

    if (res.statusCode === 200) {
      try {
        const data = JSON.parse(res.body);
        this.clearBackoff();
        try {
          const dir = path.dirname(this.dedicatedCachePath);
          if (!fs.existsSync(dir)) fs.mkdirSync(dir, { recursive: true });
          fs.writeFileSync(this.dedicatedCachePath, JSON.stringify({ timestamp: Date.now(), data }), 'utf8');
        } catch (_) {}
        return this.buildPayload(data, false);
      } catch (_) {}
    }

    // Fallback to cache or synthetic active session representation
    return this.fetchFromCache(activeToken);
  }

  fetchFromCache(activeToken = null) {
    // 1. Check dedicated cache first
    try {
      if (fs.existsSync(this.dedicatedCachePath)) {
        const cached = JSON.parse(fs.readFileSync(this.dedicatedCachePath, 'utf8').replace(/^\uFEFF/, ''));
        if (cached?.data) {
          const age = cached.timestamp ? Date.now() - cached.timestamp : Date.now() - fs.statSync(this.dedicatedCachePath).mtimeMs;
          return markOutdated(this.buildPayload(cached.data, true), age, CHATGPT_SIGNIN_HINT);
        }
      }
    } catch (_) {}

    // 2. Check fallback candidates
    try {
      const appData = process.env.APPDATA || path.join(os.homedir(), 'AppData', 'Roaming');
      const localApp = process.env.LOCALAPPDATA || path.join(os.homedir(), 'AppData', 'Local');
      const candidates = [
        path.join(os.homedir(), '.chatgpt', 'status-cache.json'),
        path.join(os.homedir(), '.codex', 'session.json'),
        path.join(appData, 'ChatGPT', 'status-cache.json'),
        path.join(localApp, 'ChatGPT', 'status-cache.json')
      ];

      for (const cachePath of candidates) {
        if (fs.existsSync(cachePath)) {
          const raw = JSON.parse(fs.readFileSync(cachePath, 'utf8').replace(/^\uFEFF/, ''));
          const rem4o = raw.rem_4o ?? raw.remaining_pct_4o ?? 100;
          const remO1 = raw.rem_o1 ?? raw.remaining_pct_o1 ?? 100;
          const reset4o = raw.reset_4o || '3h';
          const resetO1 = raw.reset_o1 || '7d';

          return {
            provider: 'chatgpt_subscription',
            account: raw.account || 'ChatGPT Plus / Pro (Cache)',
            plan: raw.plan || 'ChatGPT Plus',
            mode: 'web_session',
            groups: [
              {
                name: 'ChatGPT',
                description: 'ChatGPT subscription usage limits (local cache)',
                provider: 'ChatGPT',
                buckets: [
                  {
                    id: 'chatgpt-4o-3h',
                    name: 'GPT-4o (3h)',
                    remaining_pct: rem4o,
                    reset_in: reset4o,
                    detail: `3h window (${rem4o}% available)`
                  },
                  {
                    id: 'chatgpt-o1-weekly',
                    name: 'o1 Reasoning (Weekly)',
                    remaining_pct: remO1,
                    reset_in: resetO1,
                    detail: `Weekly o1 quota (${remO1}% available)`
                  }
                ]
              }
            ]
          };
        }
      }
    } catch (_) {}

    // If an active token was supplied manually but no live API / cache returned:
    if (activeToken) {
      return {
        provider: 'chatgpt_subscription',
        account: 'ChatGPT Plus / Pro',
        plan: 'ChatGPT Subscription',
        mode: 'web_session',
        groups: [
          {
            name: 'ChatGPT',
            description: 'ChatGPT subscription usage limits',
            provider: 'ChatGPT',
            buckets: [
              {
                id: 'chatgpt-4o-3h',
                name: 'GPT-4o (3h)',
                remaining_pct: 100,
                reset_in: '3h',
                detail: '3h window (100% available)'
              },
              {
                id: 'chatgpt-o1-weekly',
                name: 'o1 Reasoning (Weekly)',
                remaining_pct: 100,
                reset_in: '7d',
                detail: 'Weekly o1 quota (100% available)'
              }
            ]
          }
        ]
      };
    }

    return null;
  }
}

module.exports = { ChatGPTSubscriptionProvider };
