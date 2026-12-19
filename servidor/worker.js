// Servidor de Zoe (Cloudflare Workers). Guarda tu clave de Gemini en secreto, deja entrar con Google
// y limita cuántos mensajes puede usar cada persona por día. Las personas nunca ven tu clave.
//
// Variables (ver LEEME-SERVIDOR.txt):
//   GEMINI_KEY        (secreto)  tu clave de Google AI Studio
//   TOKEN_SECRET      (secreto)  una frase larga y al azar para firmar las sesiones
//   GOOGLE_CLIENT_ID  (variable) el ID de cliente de Google que usa la app
//   DAILY_LIMIT       (variable) mensajes por persona y por día (por defecto 150)
//   MAX_USERS         (variable) tope de personas registradas, 0 = sin tope (por defecto 0)
//   ALLOWED_ORIGINS   (variable) orígenes extra separados por coma (opcional)
//   USERS             (KV)       almacenamiento de personas y contadores

const GOOGLE = 'https://generativelanguage.googleapis.com';
const DAY = 86400;

const enc = new TextEncoder();
const b64u = (buf) => btoa(String.fromCharCode(...new Uint8Array(buf))).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
const unb64u = (s) => Uint8Array.from(atob(s.replace(/-/g, '+').replace(/_/g, '/')), (c) => c.charCodeAt(0));

async function hmacKey(secret) {
  return crypto.subtle.importKey('raw', enc.encode(secret), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign', 'verify']);
}
async function signToken(payload, secret) {
  const body = b64u(enc.encode(JSON.stringify(payload)));
  const sig = await crypto.subtle.sign('HMAC', await hmacKey(secret), enc.encode(body));
  return body + '.' + b64u(sig);
}
async function readToken(tok, secret) {
  try {
    const [body, sig] = String(tok || '').split('.');
    if (!body || !sig) return null;
    const ok = await crypto.subtle.verify('HMAC', await hmacKey(secret), unb64u(sig), enc.encode(body));
    if (!ok) return null;
    const p = JSON.parse(new TextDecoder().decode(unb64u(body)));
    return p && p.exp > Date.now() / 1000 && p.sub ? p : null;
  } catch (e) { return null; }
}

function corsHeaders(request, env) {
  const origin = request.headers.get('origin') || '';
  const extra = String(env.ALLOWED_ORIGINS || '').split(',').map((s) => s.trim()).filter(Boolean);
  const ok = /^http:\/\/127\.0\.0\.1:487(2\d|30)$/.test(origin) || extra.includes(origin);
  return ok ? {
    'access-control-allow-origin': origin,
    'access-control-allow-headers': 'authorization, content-type',
    'access-control-allow-methods': 'GET, POST, OPTIONS',
    'access-control-max-age': '86400',
    vary: 'origin',
  } : { vary: 'origin' };
}
const json = (obj, status, cors) => new Response(JSON.stringify(obj), { status, headers: { 'content-type': 'application/json', 'cache-control': 'no-store', ...cors } });

async function bump(env, key, ttl) {
  const n = (parseInt(await env.USERS.get(key), 10) || 0) + 1;
  await env.USERS.put(key, String(n), { expirationTtl: ttl });
  return n;
}

async function handleAuth(request, env, cors) {
  const ip = request.headers.get('cf-connecting-ip') || 'x';
  const hour = new Date().toISOString().slice(0, 13);
  if ((parseInt(await env.USERS.get('ip:' + ip + ':' + hour), 10) || 0) >= 20) return json({ error: 'demasiados' }, 429, cors);
  await bump(env, 'ip:' + ip + ':' + hour, 7200);
  let body; try { body = await request.json(); } catch (e) { return json({ error: 'pedido' }, 400, cors); }
  const at = String(body && body.access_token || '');
  if (at.length < 20 || at.length > 4096) return json({ error: 'pedido' }, 400, cors);
  const r = await fetch('https://oauth2.googleapis.com/tokeninfo?access_token=' + encodeURIComponent(at));
  if (!r.ok) return json({ error: 'google' }, 401, cors);
  const info = await r.json();
  if (env.GOOGLE_CLIENT_ID && info.aud !== env.GOOGLE_CLIENT_ID && info.azp !== env.GOOGLE_CLIENT_ID) return json({ error: 'google' }, 401, cors);
  if (!info.sub || !info.email || String(info.email_verified) !== 'true') return json({ error: 'google' }, 401, cors);
  const ukey = 'u:' + info.sub;
  if (!(await env.USERS.get(ukey))) {
    const max = parseInt(env.MAX_USERS, 10) || 0;
    const count = parseInt(await env.USERS.get('n:users'), 10) || 0;
    if (max && count >= max) return json({ error: 'cupo' }, 403, cors);
    await env.USERS.put(ukey, JSON.stringify({ email: info.email, creado: new Date().toISOString() }));
    await env.USERS.put('n:users', String(count + 1));
  }
  const token = await signToken({ sub: info.sub, email: info.email, exp: Math.floor(Date.now() / 1000) + 30 * DAY }, env.TOKEN_SECRET);
  return json({ token, email: info.email }, 200, cors);
}

async function handleProxy(request, env, cors, url) {
  const m = /^\/v1beta\/models(?:\/([\w.-]+):(streamGenerateContent|generateContent))?$/.exec(url.pathname);
  if (!m) return json({ error: 'ruta' }, 404, cors);
  const auth = (request.headers.get('authorization') || '').replace(/^Bearer\s+/i, '');
  const who = await readToken(auth, env.TOKEN_SECRET);
  if (!who) return json({ error: 'sesion' }, 401, cors);
  if (m[2]) {
    if (request.method !== 'POST') return json({ error: 'metodo' }, 405, cors);
    const limit = parseInt(env.DAILY_LIMIT, 10) || 150;
    const qkey = 'q:' + who.sub + ':' + new Date().toISOString().slice(0, 10);
    const used = parseInt(await env.USERS.get(qkey), 10) || 0;
    if (used >= limit) return json({ error: 'cuota' }, 429, cors);
    await env.USERS.put(qkey, String(used + 1), { expirationTtl: 2 * DAY });
  } else if (request.method !== 'GET') return json({ error: 'metodo' }, 405, cors);
  const cl = parseInt(request.headers.get('content-length') || '0', 10);
  if (cl > 12 * 1024 * 1024) return json({ error: 'grande' }, 413, cors);
  const up = new URL(GOOGLE + url.pathname);
  for (const [k, v] of url.searchParams) if (k !== 'key') up.searchParams.set(k, v);
  up.searchParams.set('key', env.GEMINI_KEY);
  const resp = await fetch(up.toString(), {
    method: request.method,
    headers: { 'content-type': request.headers.get('content-type') || 'application/json' },
    body: request.method === 'POST' ? request.body : undefined,
  });
  const h = new Headers(resp.headers);
  for (const k of ['content-encoding', 'content-length', 'set-cookie']) h.delete(k);
  for (const [k, v] of Object.entries(cors)) h.set(k, v);
  h.set('cache-control', 'no-store');
  return new Response(resp.body, { status: resp.status, headers: h });
}

// Borrar mi cuenta: elimina el registro de la persona (derecho a eliminar sus datos).
async function handleDelete(request, env, cors) {
  const who = await readToken((request.headers.get('authorization') || '').replace(/^Bearer\s+/i, ''), env.TOKEN_SECRET);
  if (!who) return json({ error: 'sesion' }, 401, cors);
  if (await env.USERS.get('u:' + who.sub)) {
    await env.USERS.delete('u:' + who.sub);
    const count = parseInt(await env.USERS.get('n:users'), 10) || 1;
    await env.USERS.put('n:users', String(Math.max(0, count - 1)));
  }
  return json({ ok: true }, 200, cors);
}

export default {
  async fetch(request, env) {
    const cors = corsHeaders(request, env);
    const url = new URL(request.url);
    if (request.method === 'OPTIONS') return new Response(null, { status: 204, headers: cors });
    try {
      if (url.pathname === '/' || url.pathname === '/salud') return json({ ok: true, servicio: 'zoe' }, 200, cors);
      if (url.pathname === '/auth' && request.method === 'POST') return await handleAuth(request, env, cors);
      if (url.pathname === '/borrar' && request.method === 'POST') return await handleDelete(request, env, cors);
      if (url.pathname.startsWith('/v1beta/')) return await handleProxy(request, env, cors, url);
      return json({ error: 'ruta' }, 404, cors);
    } catch (e) {
      return json({ error: 'servidor' }, 500, cors);
    }
  },
};
