import WebSocket from 'ws';
import { createPool, migrate, type Db } from '../src/db.js';
import { buildApp } from '../src/app.js';
import { loadConfig } from '../src/config.js';

export const TEST_DB = process.env.TEST_DATABASE_URL ?? 'postgres://kivora:kivora_dev@localhost:5432/kivora_test';

export async function startServer(env: Record<string, string> = {}) {
  Object.assign(process.env, {
    DATABASE_URL: TEST_DB, JWT_SECRET: 'test-secret-test-secret-test-secret-123', AGE_VERIFICATION_PROVIDER: 'dev',
    ADMIN_EMAILS: 'admin@kivora.test', NODE_ENV: 'test', AUTH_RATE_LIMIT_PER_MIN: '1000', ...env,
  });
  const cfg = loadConfig();
  const db: Db = createPool(cfg.databaseUrl);
  await db.query('DROP SCHEMA public CASCADE; CREATE SCHEMA public;');
  await migrate(db);
  const app = await buildApp(cfg, db, { logger: false });
  await app.listen({ port: 0, host: '127.0.0.1' });
  const addr = app.server.address();
  const port = typeof addr === 'object' && addr ? addr.port : 0;
  const base = `http://127.0.0.1:${port}`;

  async function api(method: string, path: string, token?: string, body?: unknown) {
    const res = await fetch(base + path, {
      method,
      headers: { ...(body !== undefined ? { 'content-type': 'application/json' } : {}), ...(token ? { authorization: `Bearer ${token}` } : {}) },
      body: body !== undefined ? JSON.stringify(body) : undefined,
    });
    const text = await res.text();
    return { status: res.status, body: text ? JSON.parse(text) : null };
  }

  let n = 0;
  async function register(over: Partial<{ email: string; kivoraId: string; birthDate: string; displayName: string }> = {}) {
    n++;
    const r = await api('POST', '/v1/auth/register', undefined, {
      email: over.email ?? `user${n}_${Date.now()}@kivora.test`,
      password: 'contraseña-segura-1',
      displayName: over.displayName ?? `Usuario ${n}`,
      kivoraId: over.kivoraId ?? `user${n}_${Math.floor(Math.random() * 1e6)}`,
      birthDate: over.birthDate ?? '1990-05-01',
    });
    if (r.status !== 201) throw new Error('registro fallido: ' + JSON.stringify(r.body));
    return r.body as { user: any; accessToken: string; refreshToken: string };
  }

  async function ws(token: string) {
    const sock = new WebSocket(`ws://127.0.0.1:${port}/ws`);
    const events: any[] = [];
    const waiters: { pred: (e: any) => boolean; resolve: (e: any) => void }[] = [];
    sock.on('message', (d) => {
      const e = JSON.parse(d.toString());
      events.push(e);
      for (const w of [...waiters]) if (w.pred(e)) { waiters.splice(waiters.indexOf(w), 1); w.resolve(e); }
    });
    await new Promise((r) => sock.on('open', r));
    const client = {
      sock, events,
      send: (m: unknown) => sock.send(JSON.stringify(m)),
      wait: (pred: (e: any) => boolean, ms = 3000) => new Promise<any>((resolve, reject) => {
        const found = events.find(pred);
        if (found) { events.splice(events.indexOf(found), 1); return resolve(found); }
        const t = setTimeout(() => reject(new Error('timeout esperando evento; recibidos: ' + JSON.stringify(events))), ms);
        waiters.push({ pred, resolve: (e) => { clearTimeout(t); events.splice(events.indexOf(e), 1); resolve(e); } });
      }),
      close: () => sock.close(),
    };
    client.send({ type: 'auth', token });
    await client.wait((e) => e.type === 'ready');
    return client;
  }

  return {
    app, db, api, register, ws,
    stop: async () => { await app.close(); await db.end(); },
  };
}
