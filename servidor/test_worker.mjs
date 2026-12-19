import worker from './worker.js';
const kv = new Map();
const env = { GEMINI_KEY: 'GK', TOKEN_SECRET: 'secreto-largo-de-prueba', GOOGLE_CLIENT_ID: 'cid.apps.googleusercontent.com', DAILY_LIMIT: '3', MAX_USERS: '2',
  USERS: { get: async (k) => kv.get(k) ?? null, put: async (k, v) => { kv.set(k, v); }, delete: async (k) => { kv.delete(k); } } };
const seen = [];
globalThis.fetch = async (u, init) => {
  u = String(u); seen.push(u);
  if (u.startsWith('https://oauth2.googleapis.com/tokeninfo')) {
    const t = new URL(u).searchParams.get('access_token');
    if (t.startsWith('bad')) return new Response('{}', { status: 400 });
    const n = t.slice(0, 6);
    return new Response(JSON.stringify({ aud: t.includes('WRONGAUD') ? 'otro' : 'cid.apps.googleusercontent.com', sub: 'sub-' + n, email: n + '@gmail.com', email_verified: 'true' }), { status: 200 });
  }
  if (u.startsWith('https://generativelanguage.googleapis.com')) return new Response('data: {"ok":1}\n\n', { status: 200, headers: { 'content-type': 'text/event-stream' } });
  throw new Error('url inesperada ' + u);
};
const O = 'http://127.0.0.1:48721';
const call = (path, o = {}) => worker.fetch(new Request('https://z.example' + path, { ...o, headers: { origin: O, 'content-type': 'application/json', ...(o.headers || {}) } }), env);
const ok = (c, m) => { console.log(c ? 'OK  ' : 'FALLA', m); if (!c) process.exitCode = 1; };
let r = await call('/auth', { method: 'OPTIONS' }); ok(r.status === 204 && r.headers.get('access-control-allow-origin') === O, 'CORS preflight para 127.0.0.1:48721');
r = await worker.fetch(new Request('https://z.example/auth', { method: 'OPTIONS', headers: { origin: 'https://malo.com' } }), env); ok(!r.headers.get('access-control-allow-origin'), 'origen ajeno no recibe CORS');
r = await call('/auth', { method: 'POST', body: JSON.stringify({ access_token: 'bad-token-bad-token-bad-token' }) }); ok(r.status === 401, 'token de Google falso → 401');
r = await call('/auth', { method: 'POST', body: JSON.stringify({ access_token: 'aaaaaaWRONGAUD-xxxxxxxxxxxxxxxx' }) }); ok(r.status === 401, 'aud de otra app → 401');
r = await call('/auth', { method: 'POST', body: JSON.stringify({ access_token: 'ana111-aaaaaaaaaaaaaaaaaaaaaaaa' }) }); const a = await r.json(); ok(r.status === 200 && a.token && a.email === 'ana111@gmail.com', 'login válido da token');
const T = a.token, H = { authorization: 'Bearer ' + T };
r = await call('/v1beta/models/gemini-x:streamGenerateContent?alt=sse&key=ROBADA', { method: 'POST', headers: H, body: '{"contents":[]}' });
ok(r.status === 200 && (await r.text()).includes('ok') , 'proxy responde');
const up = seen.filter((s) => s.includes('generativelanguage')).pop(); ok(up.includes('key=GK') && !up.includes('ROBADA') && up.includes('alt=sse'), 'usa MI clave y descarta la del cliente: ' + up);
r = await call('/v1beta/models?pageSize=200', { headers: H }); ok(r.status === 200, 'lista de modelos sin gastar cuota');
for (let i = 0; i < 2; i++) await call('/v1beta/models/m:generateContent', { method: 'POST', headers: H, body: '{}' });
r = await call('/v1beta/models/m:generateContent', { method: 'POST', headers: H, body: '{}' }); const q = await r.text(); ok(r.status === 429 && q.includes('"cuota"'), 'cuota diaria (3) agotada → 429 cuota');
r = await call('/v1beta/models/m:generateContent', { method: 'POST', body: '{}' }); ok(r.status === 401, 'sin token → 401');
r = await call('/v1beta/models/m:generateContent', { method: 'POST', headers: { authorization: 'Bearer ' + T.slice(0, -3) + 'abc' }, body: '{}' }); ok(r.status === 401, 'token manipulado → 401');
r = await call('/v1beta/files', { headers: H }); ok(r.status === 404, 'solo rutas de modelos (no /files)');
r = await call('/auth', { method: 'POST', body: JSON.stringify({ access_token: 'bea222-aaaaaaaaaaaaaaaaaaaaaaaa' }) }); ok(r.status === 200, 'segunda persona entra');
r = await call('/auth', { method: 'POST', body: JSON.stringify({ access_token: 'cat333-aaaaaaaaaaaaaaaaaaaaaaaa' }) }); const c3 = await r.json(); ok(r.status === 403 && c3.error === 'cupo', 'tercera persona: tope de usuarios → cupo');
r = await call('/borrar', { method: 'POST', headers: H }); ok(r.status === 200 && !kv.has('u:sub-ana111'), 'borrar mi cuenta elimina el registro');
r = await call('/auth', { method: 'POST', body: JSON.stringify({ access_token: 'cat333-aaaaaaaaaaaaaaaaaaaaaaaa' }) }); ok(r.status === 200, 'al liberar un lugar, la tercera entra');
