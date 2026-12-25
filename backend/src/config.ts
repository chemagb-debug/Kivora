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
  const storageDriver = (process.env.STORAGE_DRIVER ?? 'local') as 'local' | 's3';
  if (!['local', 's3'].includes(storageDriver)) throw new Error('STORAGE_DRIVER debe ser local o s3');
  if (storageDriver === 's3') for (const n of ['S3_BUCKET', 'S3_ACCESS_KEY_ID', 'S3_SECRET_ACCESS_KEY']) req(n);
  const translationProvider = (process.env.TRANSLATION_PROVIDER ?? 'none') as 'none' | 'deepl' | 'libretranslate';
  if (!['none', 'deepl', 'libretranslate'].includes(translationProvider)) throw new Error('TRANSLATION_PROVIDER debe ser none, deepl o libretranslate');
  if (translationProvider === 'deepl') req('DEEPL_API_KEY');
  if (translationProvider === 'libretranslate') req('LIBRETRANSLATE_URL');
  const phoneProvider = (process.env.PHONE_VERIFICATION_PROVIDER ?? 'none') as 'none' | 'whatsapp' | 'dev';
  if (!['none', 'whatsapp', 'dev'].includes(phoneProvider)) throw new Error('PHONE_VERIFICATION_PROVIDER debe ser none, whatsapp o dev');
  if (phoneProvider === 'dev' && nodeEnv === 'production' && process.env.ALLOW_DEV_PHONE_VERIFICATION_IN_PRODUCTION !== 'true') {
    throw new Error('PHONE_VERIFICATION_PROVIDER=dev no está permitido en producción');
  }
  if (phoneProvider === 'whatsapp') for (const n of ['WHATSAPP_NUMBER', 'WHATSAPP_VERIFY_TOKEN', 'WHATSAPP_APP_SECRET']) req(n);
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
    storage: {
      driver: storageDriver,
      localDir: process.env.UPLOAD_DIR ?? './data/uploads',
      s3Bucket: process.env.S3_BUCKET,
      s3Endpoint: process.env.S3_ENDPOINT || undefined,
      s3Region: process.env.S3_REGION ?? 'auto',
      s3AccessKeyId: process.env.S3_ACCESS_KEY_ID,
      s3SecretAccessKey: process.env.S3_SECRET_ACCESS_KEY,
      signedUrlTtlSec: Number(process.env.S3_SIGNED_URL_TTL_SEC ?? 300),
      maxUploadMb: Number(process.env.MAX_UPLOAD_MB ?? 25),
    },
    calls: {
      stunUrls: (process.env.STUN_URLS ?? 'stun:stun.l.google.com:19302').split(',').map((s) => s.trim()).filter(Boolean),
      turnUrls: (process.env.TURN_URLS ?? '').split(',').map((s) => s.trim()).filter(Boolean),
      turnSecret: process.env.TURN_SECRET ?? '',
      turnTtlSec: Number(process.env.TURN_CREDENTIAL_TTL_SEC ?? 3600),
      ringTimeoutSec: Number(process.env.CALL_RING_TIMEOUT_SEC ?? 45),
      // TURN gestionado de Cloudflare (alternativa a coturn propio)
      cloudflareTurnKeyId: process.env.CLOUDFLARE_TURN_KEY_ID ?? '',
      cloudflareTurnApiToken: process.env.CLOUDFLARE_TURN_API_TOKEN ?? '',
    },
    push: {
      fcmServiceAccountJson: process.env.FCM_SERVICE_ACCOUNT_JSON ?? '',
    },
    translation: {
      provider: translationProvider,
      deeplApiKey: process.env.DEEPL_API_KEY ?? '',
      deeplApiUrl: process.env.DEEPL_API_URL ?? 'https://api-free.deepl.com',
      libreUrl: process.env.LIBRETRANSLATE_URL ?? '',
      libreApiKey: process.env.LIBRETRANSLATE_API_KEY ?? '',
    },
    phone: {
      provider: phoneProvider,
      // Por defecto, con un proveedor activo el número es obligatorio para usar la app
      required: phoneProvider !== 'none' && process.env.REQUIRE_PHONE !== 'false',
      defaultRegion: process.env.PHONE_DEFAULT_REGION ?? 'ES',
      whatsappNumber: (process.env.WHATSAPP_NUMBER ?? '').replace(/[^0-9]/g, ''),
      whatsappVerifyToken: process.env.WHATSAPP_VERIFY_TOKEN ?? '',
      whatsappAppSecret: process.env.WHATSAPP_APP_SECRET ?? '',
      challengeTtlMin: Number(process.env.PHONE_CHALLENGE_TTL_MIN ?? 15),
    },
    apk: {
      // Token de GitHub de SOLO LECTURA del repositorio (contenido) para servir la APK a los invitados
      githubToken: process.env.APK_GITHUB_TOKEN ?? '',
      githubRepo: process.env.APK_GITHUB_REPO ?? '',
      githubBranch: process.env.APK_GITHUB_BRANCH ?? 'apk-builds',
      githubPath: process.env.APK_GITHUB_PATH ?? 'kivora.apk',
    },
    adminEmails: (process.env.ADMIN_EMAILS ?? '').split(',').map((s) => s.trim().toLowerCase()).filter(Boolean),
  };
}
export type Config = ReturnType<typeof loadConfig>;
