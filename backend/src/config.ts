// Configuración leída de variables de entorno. Nunca se incluyen secretos en el código.
function req(name: string, fallback?: string): string {
  const v = process.env[name] ?? fallback;
  if (v === undefined || v === '') throw new Error(`Falta la variable de entorno ${name}`);
  return v;
}

export type AgeVerificationProvider = 'none' | 'dev' | 'admin';

export function loadConfig() {
  const nodeEnv = process.env.NODE_ENV ?? 'development';
  const provider = (process.env.AGE_VERIFICATION_PROVIDER ?? 'admin') as AgeVerificationProvider;
  if (!['none', 'dev', 'admin'].includes(provider)) {
    throw new Error('AGE_VERIFICATION_PROVIDER debe ser none, dev o admin');
  }
  if (provider === 'dev' && nodeEnv === 'production' && process.env.ALLOW_DEV_AGE_VERIFICATION_IN_PRODUCTION !== 'true') {
    throw new Error('AGE_VERIFICATION_PROVIDER=dev no está permitido en producción');
  }
  const jwtSecret = req('JWT_SECRET');
  if (nodeEnv === 'production' && jwtSecret.length < 32) {
    throw new Error('JWT_SECRET debe tener al menos 32 caracteres en producción');
  }
  return {
    nodeEnv,
    port: Number(process.env.PORT ?? 8080),
    host: process.env.HOST ?? '0.0.0.0',
    databaseUrl: req('DATABASE_URL'),
    jwtSecret,
    anonSecret: req('RETRO_ANON_SECRET', jwtSecret + ':retro'),
    accessTokenTtlSec: Number(process.env.ACCESS_TOKEN_TTL_SEC ?? 900),
    refreshTokenTtlDays: Number(process.env.REFRESH_TOKEN_TTL_DAYS ?? 60),
    ageVerificationProvider: provider,
    minRegistrationAge: Number(process.env.MIN_REGISTRATION_AGE ?? 14),
    retroMessageRetentionDays: Number(process.env.RETRO_MESSAGE_RETENTION_DAYS ?? 7),
    authRateLimitPerMin: Number(process.env.AUTH_RATE_LIMIT_PER_MIN ?? 10),
    corsOrigin: process.env.CORS_ORIGIN ?? '*',
    adminEmails: (process.env.ADMIN_EMAILS ?? '').split(',').map((s) => s.trim().toLowerCase()).filter(Boolean),
  };
}
export type Config = ReturnType<typeof loadConfig>;
