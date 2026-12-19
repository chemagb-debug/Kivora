import type { FastifyInstance } from 'fastify';
import { ApiError, conflict, forbidden, notFound } from '../errors.js';
import { ageFromBirthDate } from '../auth.js';

/**
 * Verificación de mayoría de edad para KIVORA RETRO.
 *
 * Diseño proporcional (ver docs/AGE_VERIFICATION.md):
 *  1. Fecha de nacimiento declarada al registrarse (filtro previo, nunca suficiente por sí sola).
 *  2. Verificación por un proveedor. La app solo recibe "es mayor de 18: sí/no", nunca el documento.
 *
 * Proveedores disponibles en esta versión:
 *  - admin: el usuario solicita verificación y un administrador la aprueba (para pilotos cerrados).
 *  - dev:   aprobación automática para PRUEBAS. Prohibido en producción (el servidor no arranca).
 *  - none:  verificación desactivada; RETRO queda cerrado.
 * Proveedores externos (EUDI Wallet / app europea de verificación de edad, Yoti, Veriff...) requieren
 * contrato y claves; la integración se añade implementando un nuevo proveedor aquí.
 */
export async function ageRoutes(app: FastifyInstance) {
  const { db, cfg } = app;

  app.get('/', async (req) => {
    const user = await app.requireAuth(req);
    const u = (await db.query('SELECT birth_date, age_verified_at, age_verification_method FROM users WHERE id=$1', [user.id])).rows[0];
    const pending = await db.query(`SELECT id, created_at FROM age_verification_requests WHERE user_id=$1 AND status='pending' ORDER BY created_at DESC LIMIT 1`, [user.id]);
    const last = await db.query(`SELECT status, decided_at FROM age_verification_requests WHERE user_id=$1 ORDER BY created_at DESC LIMIT 1`, [user.id]);
    return {
      provider: cfg.ageVerificationProvider,
      declaredAdult: ageFromBirthDate(u.birth_date) >= 18,
      verified: !!u.age_verified_at,
      verifiedAt: u.age_verified_at,
      method: u.age_verification_method,
      pendingRequest: pending.rows[0] ? { id: pending.rows[0].id, createdAt: pending.rows[0].created_at } : null,
      lastStatus: last.rows[0]?.status ?? null,
    };
  });

  app.post('/start', { config: { rateLimit: { max: Math.max(5, cfg.authRateLimitPerMin), timeWindow: '1 minute' } } }, async (req) => {
    const user = await app.requireAuth(req);
    const u = (await db.query('SELECT birth_date, age_verified_at FROM users WHERE id=$1', [user.id])).rows[0];
    if (!u) throw notFound('Usuario');
    if (u.age_verified_at) return { status: 'approved' };
    if (ageFromBirthDate(u.birth_date) < 18) throw forbidden('KIVORA RETRO es solo para mayores de 18 años');

    switch (cfg.ageVerificationProvider) {
      case 'none':
        throw new ApiError(501, 'age_verification_unavailable', 'La verificación de edad no está configurada en este servidor');
      case 'dev': {
        await db.query(`INSERT INTO age_verification_requests (user_id, provider, status, decided_at) VALUES ($1,'dev','approved',now())`, [user.id]);
        await db.query(`UPDATE users SET age_verified_at=now(), age_verification_method='dev_test_only' WHERE id=$1`, [user.id]);
        return { status: 'approved', warning: 'Verificación de PRUEBA (modo dev). No válida en producción.' };
      }
      case 'admin': {
        const p = await db.query(`SELECT 1 FROM age_verification_requests WHERE user_id=$1 AND status='pending'`, [user.id]);
        if (p.rowCount) throw conflict('Ya tienes una solicitud pendiente', 'already_pending');
        await db.query(`INSERT INTO age_verification_requests (user_id, provider, status) VALUES ($1,'admin','pending')`, [user.id]);
        return { status: 'pending' };
      }
    }
  });
}
