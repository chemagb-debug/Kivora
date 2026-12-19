import type { FastifyInstance } from 'fastify';
import { parse, z } from '../validate.js';
import { ageFromBirthDate, hashPassword, newRefreshToken, sha256, signAccess, verifyPassword } from '../auth.js';
import { ApiError, badRequest, conflict } from '../errors.js';
import { selfUser } from '../serializers.js';

const registerSchema = z.object({
  email: z.email().max(200),
  password: z.string().min(8, 'mínimo 8 caracteres').max(200),
  displayName: z.string().trim().min(1).max(60),
  kivoraId: z.string().regex(/^[a-zA-Z0-9_.]{3,24}$/, '3-24 caracteres: letras, números, _ o .'),
  birthDate: z.string().regex(/^\d{4}-\d{2}-\d{2}$/, 'formato AAAA-MM-DD'),
  deviceName: z.string().max(80).optional(),
});

const loginSchema = z.object({
  email: z.string().max(200),
  password: z.string().max(200),
  deviceName: z.string().max(80).optional(),
});

export async function authRoutes(app: FastifyInstance) {
  const { db, cfg } = app;
  const dummyHash = hashPassword('kivora-dummy-password');
  const strict = { config: { rateLimit: { max: cfg.authRateLimitPerMin, timeWindow: '1 minute' } } };

  async function issueSession(userId: string, deviceName?: string) {
    const refresh = newRefreshToken();
    const r = await db.query(
      `INSERT INTO sessions (user_id, token_hash, device_name, expires_at)
       VALUES ($1,$2,$3, now() + ($4 || ' days')::interval) RETURNING id`,
      [userId, sha256(refresh), deviceName || 'Dispositivo', String(cfg.refreshTokenTtlDays)],
    );
    const sid = r.rows[0].id;
    return { accessToken: signAccess(cfg, userId, sid), refreshToken: refresh, sessionId: sid, expiresIn: cfg.accessTokenTtlSec };
  }

  app.post('/register', strict, async (req, reply) => {
    const b = parse(registerSchema, req.body);
    const birth = new Date(b.birthDate + 'T00:00:00Z');
    if (isNaN(birth.getTime()) || birth > new Date()) throw badRequest('Fecha de nacimiento no válida');
    const age = ageFromBirthDate(b.birthDate);
    if (age > 120) throw badRequest('Fecha de nacimiento no válida');
    if (age < cfg.minRegistrationAge) {
      throw new ApiError(403, 'too_young', `Debes tener al menos ${cfg.minRegistrationAge} años para registrarte`);
    }
    const exists = await db.query('SELECT email = $1 AS e, kivora_id = $2 AS k FROM users WHERE email=$1 OR kivora_id=$2', [b.email, b.kivoraId]);
    if (exists.rows.some((r) => r.e)) throw conflict('Ese email ya está registrado', 'email_taken');
    if (exists.rows.some((r) => r.k)) throw conflict('Ese ID de KIVORA ya está en uso', 'kivora_id_taken');
    const isAdmin = cfg.adminEmails.includes(b.email.toLowerCase());
    const colors = ['#8B5CF6', '#3B82F6', '#14B8A6', '#EC4899', '#F59E0B', '#06B6D4', '#A855F7'];
    const u = await db.query(
      `INSERT INTO users (email, password_hash, display_name, kivora_id, birth_date, is_admin, avatar_color)
       VALUES ($1,$2,$3,$4,$5,$6,$7) RETURNING *`,
      [b.email, await hashPassword(b.password), b.displayName, b.kivoraId, b.birthDate, isAdmin, colors[Math.floor(Math.random() * colors.length)]],
    );
    const tokens = await issueSession(u.rows[0].id, b.deviceName);
    reply.status(201);
    return { user: selfUser(u.rows[0]), ...tokens };
  });

  app.post('/login', strict, async (req) => {
    const b = parse(loginSchema, req.body);
    const u = await db.query('SELECT * FROM users WHERE email=$1 OR kivora_id=$1', [b.email.trim()]);
    const user = u.rows[0];
    // Verificación siempre, para no filtrar si la cuenta existe por tiempo de respuesta.
    const ok = user ? await verifyPassword(user.password_hash, b.password) : (await verifyPassword(await dummyHash, b.password), false);
    if (!user || !ok) throw new ApiError(401, 'invalid_credentials', 'Email o contraseña incorrectos');
    return { user: selfUser(user), ...(await issueSession(user.id, b.deviceName)) };
  });

  app.post('/refresh', strict, async (req) => {
    const b = parse(z.object({ refreshToken: z.string().min(10).max(200) }), req.body);
    const r = await db.query(
      'SELECT * FROM sessions WHERE token_hash=$1 AND revoked_at IS NULL AND expires_at > now()',
      [sha256(b.refreshToken)],
    );
    const s = r.rows[0];
    if (!s) throw new ApiError(401, 'invalid_refresh', 'La sesión ha caducado, vuelve a iniciar sesión');
    // Rotación del refresh token
    const refresh = newRefreshToken();
    await db.query('UPDATE sessions SET token_hash=$1, last_used_at=now() WHERE id=$2', [sha256(refresh), s.id]);
    return { accessToken: signAccess(cfg, s.user_id, s.id), refreshToken: refresh, sessionId: s.id, expiresIn: cfg.accessTokenTtlSec };
  });

  app.post('/logout', async (req) => {
    const user = await app.requireAuth(req);
    await db.query('UPDATE sessions SET revoked_at=now() WHERE id=$1', [user.sid]);
    app.hub.disconnectSession(user.sid);
    return { ok: true };
  });
}
