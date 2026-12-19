import { loadConfig } from './config.js';
import { createPool, migrate } from './db.js';
import { buildApp } from './app.js';
import { purgeRetro } from './retro.js';

const cfg = loadConfig();
const db = createPool(cfg.databaseUrl);
await migrate(db, (m) => console.log(m));
const app = await buildApp(cfg, db);

if (cfg.ageVerificationProvider === 'dev') {
  app.log.warn('AGE_VERIFICATION_PROVIDER=dev: la verificación de edad es SOLO DE PRUEBA. No usar con usuarios reales.');
}

// Retención limitada de RETRO: purga cada hora
const purge = async () => {
  try {
    const r = await purgeRetro(db, cfg.retroMessageRetentionDays);
    for (const id of r.rooms) app.hub.closeRetroRoom(id, 'La sala temporal ha caducado');
    if (r.messages || r.rooms.length) app.log.info({ purged: r.messages, rooms: r.rooms.length }, 'purga RETRO');
  } catch (e) {
    app.log.error(e, 'error en la purga RETRO');
  }
};
setInterval(purge, 60 * 60 * 1000).unref();
void purge();

const shutdown = async () => {
  await app.close();
  await db.end();
  process.exit(0);
};
process.on('SIGINT', shutdown);
process.on('SIGTERM', shutdown);

await app.listen({ port: cfg.port, host: cfg.host });
