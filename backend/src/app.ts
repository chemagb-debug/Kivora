import Fastify, { type FastifyInstance, type FastifyRequest } from 'fastify';
import cors from '@fastify/cors';
import rateLimit from '@fastify/rate-limit';
import websocket from '@fastify/websocket';
import multipart from '@fastify/multipart';
import type { Config } from './config.js';
import type { Db } from './db.js';
import { ApiError } from './errors.js';
import { bearer, verifyAccess, type AuthUser } from './auth.js';
import { Hub } from './realtime/hub.js';
import { authRoutes } from './routes/auth.js';
import { meRoutes } from './routes/me.js';
import { contactRoutes } from './routes/contacts.js';
import { conversationRoutes } from './routes/conversations.js';
import { worldRoutes } from './routes/world.js';
import { retroRoutes } from './routes/retro.js';
import { ageRoutes } from './routes/age.js';
import { adminRoutes } from './routes/admin.js';
import { registerWebSocket } from './realtime/ws.js';
import { CallManager } from './realtime/calls.js';
import { createStorage, type Storage } from './storage/index.js';
import { Push } from './push.js';
import { fileRoutes } from './routes/files.js';
import { translateRoutes } from './routes/translate.js';
import { callRoutes } from './routes/calls.js';
import { inviteRoutes } from './routes/invite.js';
import { phoneRoutes } from './routes/phone.js';

declare module 'fastify' {
  interface FastifyInstance {
    cfg: Config;
    db: Db;
    hub: Hub;
    storage: Storage;
    push: Push;
    calls: CallManager;
    requireAuth: (req: FastifyRequest) => Promise<AuthUser>;
    requireAdmin: (req: FastifyRequest) => Promise<AuthUser>;
  }
}

export async function buildApp(cfg: Config, db: Db, opts: { logger?: boolean } = {}): Promise<FastifyInstance> {
  const app = Fastify({
    logger: opts.logger ?? true,
    trustProxy: true,
    bodyLimit: 256 * 1024,
  });

  app.decorate('cfg', cfg);
  app.decorate('db', db);
  const hub = new Hub(cfg, db, app.log);
  app.decorate('hub', hub);
  app.decorate('storage', createStorage(cfg));
  app.decorate('push', new Push(cfg, db, hub, app.log));
  const calls = new CallManager(app);
  app.decorate('calls', calls);
  hub.onRemove((conn) => calls.onDisconnect(conn));

  app.decorate('requireAuth', async (req: FastifyRequest) => {
    const token = bearer(req);
    if (!token) throw new ApiError(401, 'unauthorized', 'Falta el token de acceso');
    const user = verifyAccess(cfg, token);
    // Revocar un dispositivo invalida su acceso al instante.
    const r = await db.query('SELECT 1 FROM sessions WHERE id=$1 AND user_id=$2 AND revoked_at IS NULL AND expires_at > now()', [user.sid, user.id]);
    if (r.rowCount === 0) throw new ApiError(401, 'session_revoked', 'La sesión ha sido cerrada');
    return user;
  });

  app.decorate('requireAdmin', async (req: FastifyRequest) => {
    const user = await app.requireAuth(req);
    const r = await db.query('SELECT is_admin FROM users WHERE id=$1', [user.id]);
    if (!r.rows[0]?.is_admin) throw new ApiError(403, 'forbidden', 'Solo administradores');
    return user;
  });

  app.setErrorHandler((err: any, req, reply) => {
    if (err instanceof ApiError) {
      return reply.status(err.status).send({ error: { code: err.code, message: err.message } });
    }
    if (err.statusCode === 429) {
      return reply.status(429).send({ error: { code: 'rate_limited', message: 'Demasiadas peticiones, espera un momento' } });
    }
    if (err.code === 'FST_REQ_FILE_TOO_LARGE' || err.statusCode === 413) {
      return reply.status(413).send({ error: { code: 'too_large', message: `El archivo supera ${cfg.storage.maxUploadMb} MB` } });
    }
    if (err.code === 'FST_INVALID_MULTIPART_CONTENT_TYPE') {
      return reply.status(400).send({ error: { code: 'bad_request', message: 'Se esperaba multipart/form-data' } });
    }
    if (err.validation || err.code === 'FST_ERR_CTP_INVALID_JSON_BODY' || err.statusCode === 400) {
      return reply.status(400).send({ error: { code: 'bad_request', message: err.message } });
    }
    if (err.code === '22P02') {
      return reply.status(400).send({ error: { code: 'bad_request', message: 'Identificador no válido' } });
    }
    if (err.code === '23505') {
      return reply.status(409).send({ error: { code: 'conflict', message: 'Ya existe' } });
    }
    req.log.error(err);
    return reply.status(500).send({ error: { code: 'internal', message: 'Error interno' } });
  });

  await app.register(cors, { origin: cfg.corsOrigin === '*' ? true : cfg.corsOrigin.split(',') });
  // Límite por usuario autenticado (evita penalizar a todos los que comparten IP, p. ej. CGNAT móvil); si no, por IP.
  await app.register(rateLimit, {
    global: true, max: 300, timeWindow: '1 minute',
    keyGenerator: (req) => {
      const t = bearer(req);
      if (t) { try { return 'u:' + verifyAccess(cfg, t).id; } catch { /* token inválido: cae a IP */ } }
      return 'ip:' + req.ip;
    },
  });
  await app.register(multipart, { limits: { fileSize: cfg.storage.maxUploadMb * 1024 * 1024, files: 1 } });
  await app.register(websocket, { options: { maxPayload: 64 * 1024 } });

  app.get('/health', async () => {
    await db.query('SELECT 1');
    return { ok: true, service: 'kivora', version: '0.2.1' };
  });

  // Información pública del servidor: la app la usa para mostrar qué está realmente disponible.
  app.get('/v1/server-info', async () => ({
    name: 'KIVORA',
    version: '0.2.1',
    phase: 2,
    ageVerificationProvider: cfg.ageVerificationProvider,
    minRegistrationAge: cfg.minRegistrationAge,
    phoneVerification: { provider: cfg.phone.provider, required: cfg.phone.required, defaultRegion: cfg.phone.defaultRegion },
    features: {
      private: true, world: true, retro: true,
      media: true,
      maxUploadMb: cfg.storage.maxUploadMb,
      calls: true,
      groupCalls: false,
      turn: calls.turnConfigured,
      push: app.push.enabled,
      translation: cfg.translation.provider !== 'none',
      translationProvider: cfg.translation.provider,
      appDownload: !!(cfg.apk.githubRepo && cfg.apk.githubToken),
      ai: false, live: false, e2ee: false,
    },
  }));

  await app.register(authRoutes, { prefix: '/v1/auth' });
  await app.register(meRoutes, { prefix: '/v1/me' });
  await app.register(contactRoutes, { prefix: '/v1' });
  await app.register(conversationRoutes, { prefix: '/v1' });
  await app.register(worldRoutes, { prefix: '/v1' });
  await app.register(retroRoutes, { prefix: '/v1/retro' });
  await app.register(ageRoutes, { prefix: '/v1/age-verification' });
  await app.register(adminRoutes, { prefix: '/v1/admin' });
  await app.register(fileRoutes, { prefix: '/v1' });
  await app.register(translateRoutes, { prefix: '/v1' });
  await app.register(callRoutes, { prefix: '/v1/calls' });
  await app.register(inviteRoutes);
  await app.register(phoneRoutes, { prefix: '/v1' });
  await app.register(registerWebSocket);

  return app;
}
