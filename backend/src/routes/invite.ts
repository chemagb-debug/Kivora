import type { FastifyInstance } from 'fastify';
import { createReadStream, createWriteStream } from 'node:fs';
import { rename, stat } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { Readable } from 'node:stream';
import { pipeline } from 'node:stream/promises';

const esc = (s: string) => s.replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]!);

/**
 * Invitaciones: página pública /i/<id> para enviar por WhatsApp o SMS, y descarga de la APK.
 * La APK se obtiene del repositorio privado con un token de solo lectura (APK_GITHUB_TOKEN)
 * y se guarda en caché temporal; el token nunca sale del servidor.
 */
export async function inviteRoutes(app: FastifyInstance) {
  const { cfg, db } = app;
  const cacheFile = path.join(tmpdir(), 'kivora-latest.apk');
  let cachedSha: string | null = null;
  let checkedAt = 0;

  async function ensureApk(): Promise<boolean> {
    const { githubRepo, githubToken, githubBranch, githubPath } = cfg.apk;
    if (!githubRepo || !githubToken) return false;
    const headers = { Authorization: `Bearer ${githubToken}`, 'X-GitHub-Api-Version': '2022-11-28', 'User-Agent': 'kivora-server' };
    const url = `https://api.github.com/repos/${githubRepo}/contents/${githubPath}?ref=${encodeURIComponent(githubBranch)}`;
    if (Date.now() - checkedAt > 10 * 60 * 1000 || !cachedSha) {
      const meta = await fetch(url, { headers: { ...headers, Accept: 'application/vnd.github+json' }, signal: AbortSignal.timeout(10000) });
      if (!meta.ok) {
        app.log.warn({ status: meta.status }, 'no se pudo consultar la APK en GitHub');
        return cachedSha !== null;
      }
      const j: any = await meta.json();
      checkedAt = Date.now();
      if (j.sha !== cachedSha) {
        const raw = await fetch(url, { headers: { ...headers, Accept: 'application/vnd.github.raw' }, signal: AbortSignal.timeout(120000) });
        if (!raw.ok || !raw.body) return cachedSha !== null;
        const tmp = `${cacheFile}.part`;
        await pipeline(Readable.fromWeb(raw.body as any), createWriteStream(tmp));
        await rename(tmp, cacheFile);
        cachedSha = j.sha;
      }
    }
    return true;
  }

  app.get('/download/kivora.apk', { config: { rateLimit: { max: 10, timeWindow: '1 minute' } } }, async (req, reply) => {
    let ok = false;
    try { ok = await ensureApk(); } catch (e) { req.log.warn({ err: e }, 'descarga de APK falló'); }
    if (!ok) return reply.status(404).type('text/plain; charset=utf-8').send('La descarga de la app no está configurada en este servidor.');
    const st = await stat(cacheFile);
    reply.header('Content-Type', 'application/vnd.android.package-archive');
    reply.header('Content-Disposition', 'attachment; filename="kivora.apk"');
    reply.header('Content-Length', st.size);
    reply.header('Cache-Control', 'no-cache');
    return reply.send(createReadStream(cacheFile));
  });

  app.get('/i/:kivoraId', async (req, reply) => {
    const id = String((req.params as any).kivoraId ?? '').toLowerCase().slice(0, 40);
    // Solo se confirma que el ID existe; no se muestra ningún otro dato del usuario.
    const r = await db.query('SELECT kivora_id FROM users WHERE kivora_id=$1', [id]).catch(() => ({ rows: [] as any[] }));
    const handle = r.rows[0]?.kivora_id as string | undefined;
    const apk = !!(cfg.apk.githubRepo && cfg.apk.githubToken);
    const html = `<!DOCTYPE html><html lang="es"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Invitación a KIVORA</title><meta name="robots" content="noindex">
<style>body{margin:0;font-family:system-ui,sans-serif;background:#07070c;color:#f4f4f8;display:flex;min-height:100vh;align-items:center;justify-content:center}
main{max-width:420px;padding:28px}h1{font-size:30px;margin:0 0 4px;background:linear-gradient(90deg,#2dd4bf,#8b5cf6,#ec4899);-webkit-background-clip:text;color:transparent}
.s{color:#a1a1b5;margin:0 0 24px}.id{font-size:22px;font-weight:700;background:#16161f;border-radius:12px;padding:12px 16px;display:inline-block;margin:6px 0 18px}
a.b{display:block;text-align:center;background:linear-gradient(90deg,#0ea5a0,#2563eb);color:#fff;text-decoration:none;padding:14px;border-radius:14px;font-weight:700;margin:16px 0}
ol{padding-left:20px;line-height:1.6}small{color:#a1a1b5}</style></head><body><main>
<h1>KIVORA</h1><p class="s">Everything. Connected.</p>
${handle ? `<p>Te han invitado a chatear en KIVORA. Su ID es:</p><div class="id">@${esc(handle)}</div>` : `<p>Te han invitado a KIVORA.</p>`}
${apk ? `<a class="b" href="/download/kivora.apk">Descargar la app para Android</a>` : `<p><small>Pide a quien te invitó el archivo de instalación de la app.</small></p>`}
<ol><li>Instala la app${apk ? ' (si Android lo pide, permite instalar apps de este origen)' : ''}.</li>
<li>Regístrate con tu email. No hace falta tu número de teléfono.</li>
${handle ? `<li>En <b>Private → Contactos</b>, toca la persona con + y escribe <b>${esc(handle)}</b>.</li>` : ''}</ol>
<small>Versión de pruebas para Android.</small></main></body></html>`;
    return reply.type('text/html; charset=utf-8').header('Cache-Control', 'no-store').send(html);
  });
}
