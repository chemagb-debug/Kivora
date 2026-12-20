import type { FastifyInstance } from 'fastify';
import { randomUUID } from 'node:crypto';
import { createWriteStream } from 'node:fs';
import { rm, stat } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { pipeline } from 'node:stream/promises';
import { parse, z } from '../validate.js';
import { ApiError, badRequest, notFound } from '../errors.js';
import { detectFile, sanitizeName, type FileKind } from '../media.js';
import { serializeFile } from '../serializers.js';

/**
 * Subida y descarga de adjuntos.
 *  1. POST /v1/conversations/:id/files (multipart, campo "file") → devuelve el archivo.
 *  2. POST /v1/conversations/:id/messages con { fileId } para enviarlo.
 * Descarga: GET /v1/files/:id con el token. Solo miembros de la conversación.
 */
export async function fileRoutes(app: FastifyInstance) {
  const { db, storage, cfg } = app;
  const maxBytes = cfg.storage.maxUploadMb * 1024 * 1024;

  app.post('/conversations/:id/files', { config: { rateLimit: { max: 30, timeWindow: '1 minute' } } }, async (req, reply) => {
    const user = await app.requireAuth(req);
    const { id } = parse(z.object({ id: z.uuid() }), req.params);
    const m = await db.query('SELECT 1 FROM conversation_members WHERE conversation_id=$1 AND user_id=$2', [id, user.id]);
    if (!m.rowCount) throw notFound('Conversación');

    const part = await req.file({ limits: { fileSize: maxBytes, files: 1, fields: 5 } });
    if (!part) throw badRequest('Falta el archivo (campo "file")');
    const fields = Object.fromEntries(
      Object.entries(part.fields).map(([k, v]: [string, any]) => [k, v && 'value' in v ? String(v.value) : undefined]),
    );
    const meta = parse(z.object({
      kind: z.enum(['image', 'video', 'audio', 'file']).optional(),
      durationMs: z.coerce.number().int().min(0).max(6 * 3600 * 1000).optional(),
    }), fields);

    const tmp = path.join(tmpdir(), `kivora-up-${randomUUID()}`);
    try {
      await pipeline(part.file, createWriteStream(tmp));
      if (part.file.truncated) throw new ApiError(413, 'too_large', `El archivo supera ${cfg.storage.maxUploadMb} MB`);
      const size = (await stat(tmp)).size;
      if (size === 0) throw badRequest('El archivo está vacío');
      const name = sanitizeName(part.filename);
      const det = await detectFile(tmp, name, meta.kind as FileKind | undefined);
      if (!det) throw new ApiError(415, 'unsupported_type', 'Tipo de archivo no permitido');
      const fileId = randomUUID();
      const key = `c/${id}/${fileId}`;
      await storage.put(key, tmp, det.mime, size);
      const r = await db.query(
        `INSERT INTO files (id, owner_id, conversation_id, storage_key, kind, mime, size_bytes, original_name, duration_ms)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9) RETURNING *`,
        [fileId, user.id, id, key, det.kind, det.mime, size, name, det.kind === 'audio' || det.kind === 'video' ? meta.durationMs ?? null : null],
      );
      reply.status(201);
      return { file: serializeFile(r.rows[0]) };
    } finally {
      await rm(tmp, { force: true });
    }
  });

  app.get('/files/:id', async (req, reply) => {
    const user = await app.requireAuth(req);
    const { id } = parse(z.object({ id: z.uuid() }), req.params);
    const r = await db.query(
      `SELECT f.* FROM files f JOIN conversation_members m ON m.conversation_id=f.conversation_id AND m.user_id=$2
       WHERE f.id=$1 AND f.deleted_at IS NULL`,
      [id, user.id],
    );
    const f = r.rows[0];
    if (!f) throw notFound('Archivo');
    if (storage.driver === 's3') {
      // URL firmada de pocos minutos: el contenido no pasa por el servidor.
      return reply.redirect(await storage.signedUrl(f.storage_key, f.original_name, f.mime), 302);
    }
    const size = Number(f.size_bytes);
    const disp = `${f.kind === 'file' ? 'attachment' : 'inline'}; filename*=UTF-8''${encodeURIComponent(f.original_name)}`;
    reply.header('Content-Type', f.mime.startsWith('text/') ? `${f.mime}; charset=utf-8` : f.mime);
    reply.header('Content-Disposition', disp);
    reply.header('Cache-Control', 'private, max-age=86400');
    reply.header('X-Content-Type-Options', 'nosniff');
    reply.header('Accept-Ranges', 'bytes');
    // Rangos: necesarios para avanzar en vídeos y audios
    const range = /^bytes=(\d*)-(\d*)$/.exec(String(req.headers.range ?? ''));
    if (range && (range[1] || range[2])) {
      let start = range[1] ? Number(range[1]) : size - Number(range[2]);
      let end = range[1] && range[2] ? Number(range[2]) : size - 1;
      start = Math.max(0, start); end = Math.min(size - 1, end);
      if (start > end) {
        reply.header('Content-Range', `bytes */${size}`);
        return reply.status(416).send();
      }
      reply.status(206);
      reply.header('Content-Range', `bytes ${start}-${end}/${size}`);
      reply.header('Content-Length', end - start + 1);
      return reply.send(await storage.read(f.storage_key, { start, end }));
    }
    reply.header('Content-Length', size);
    return reply.send(await storage.read(f.storage_key));
  });
}

/** Marca archivos como borrados y encola su eliminación física. */
export async function queueFileDeletion(app: FastifyInstance, where: string, params: unknown[]) {
  const r = await app.db.query(`UPDATE files SET deleted_at=now() WHERE deleted_at IS NULL AND ${where} RETURNING storage_key`, params);
  if (r.rowCount) {
    await app.db.query('INSERT INTO storage_deletions (storage_key) SELECT unnest($1::text[]) ON CONFLICT DO NOTHING', [r.rows.map((x) => x.storage_key)]);
  }
}

/** Procesa la cola de borrado y limpia archivos subidos que nunca se enviaron (más de 24 h). */
export async function processStorageDeletions(app: FastifyInstance) {
  await queueFileDeletion(app, `created_at < now() - interval '24 hours' AND NOT EXISTS (SELECT 1 FROM messages WHERE file_id=files.id)`, []);
  const r = await app.db.query('SELECT storage_key FROM storage_deletions ORDER BY queued_at LIMIT 500');
  for (const { storage_key } of r.rows) {
    try {
      await app.storage.remove(storage_key);
      await app.db.query('DELETE FROM storage_deletions WHERE storage_key=$1', [storage_key]);
    } catch (e) {
      app.log.warn({ err: e, storage_key }, 'no se pudo borrar el objeto; se reintentará');
    }
  }
}
