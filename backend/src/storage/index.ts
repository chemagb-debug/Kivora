import { createReadStream, createWriteStream } from 'node:fs';
import { mkdir, rm, stat, rename } from 'node:fs/promises';
import path from 'node:path';
import { pipeline } from 'node:stream/promises';
import type { Readable } from 'node:stream';
import { S3Client, PutObjectCommand, GetObjectCommand, DeleteObjectCommand } from '@aws-sdk/client-s3';
import { getSignedUrl } from '@aws-sdk/s3-request-presigner';
import type { Config } from '../config.js';

/**
 * Almacenamiento de archivos intercambiable.
 *  - local: disco del servidor (desarrollo o VPS con volumen persistente).
 *  - s3: cualquier servicio compatible con S3 (Cloudflare R2, AWS S3, MinIO, Hetzner Object Storage).
 * El servidor nunca sirve un archivo sin comprobar antes que el usuario es miembro de la conversación.
 */
export interface Storage {
  readonly driver: 'local' | 's3';
  /** Guarda el fichero temporal `tmpPath` bajo `key`. */
  put(key: string, tmpPath: string, mime: string, size: number): Promise<void>;
  /** local: stream del contenido. */
  read(key: string, range?: { start: number; end: number }): Promise<Readable>;
  /** s3: URL firmada de corta duración. */
  signedUrl(key: string, filename: string, mime: string): Promise<string>;
  remove(key: string): Promise<void>;
}

class LocalStorage implements Storage {
  readonly driver = 'local' as const;
  constructor(private dir: string) {}
  private file(key: string) {
    const p = path.resolve(this.dir, key);
    if (!p.startsWith(path.resolve(this.dir) + path.sep)) throw new Error('clave no válida');
    return p;
  }
  async put(key: string, tmpPath: string) {
    const dest = this.file(key);
    await mkdir(path.dirname(dest), { recursive: true });
    try {
      await rename(tmpPath, dest);
    } catch {
      // distinto sistema de ficheros: copiar
      await pipeline(createReadStream(tmpPath), createWriteStream(dest));
      await rm(tmpPath, { force: true });
    }
  }
  async read(key: string, range?: { start: number; end: number }) {
    const f = this.file(key);
    await stat(f);
    return createReadStream(f, range);
  }
  async signedUrl(): Promise<string> {
    throw new Error('El almacenamiento local no genera URLs firmadas');
  }
  async remove(key: string) {
    await rm(this.file(key), { force: true });
  }
}

class S3Storage implements Storage {
  readonly driver = 's3' as const;
  private client: S3Client;
  constructor(private bucket: string, endpoint: string | undefined, region: string, accessKeyId: string, secretAccessKey: string, private ttlSec: number) {
    this.client = new S3Client({
      region,
      endpoint,
      forcePathStyle: !!endpoint,
      credentials: { accessKeyId, secretAccessKey },
    });
  }
  async put(key: string, tmpPath: string, mime: string, size: number) {
    await this.client.send(new PutObjectCommand({
      Bucket: this.bucket, Key: key, Body: createReadStream(tmpPath), ContentType: mime, ContentLength: size,
    }));
    await rm(tmpPath, { force: true });
  }
  async read(): Promise<Readable> {
    throw new Error('Con S3 se usan URLs firmadas');
  }
  async signedUrl(key: string, filename: string, mime: string) {
    const safe = encodeURIComponent(filename || 'archivo');
    return getSignedUrl(this.client, new GetObjectCommand({
      Bucket: this.bucket, Key: key,
      ResponseContentType: mime,
      ResponseContentDisposition: `inline; filename*=UTF-8''${safe}`,
    }), { expiresIn: this.ttlSec });
  }
  async remove(key: string) {
    await this.client.send(new DeleteObjectCommand({ Bucket: this.bucket, Key: key }));
  }
}

export function createStorage(cfg: Config): Storage {
  const s = cfg.storage;
  if (s.driver === 's3') {
    return new S3Storage(s.s3Bucket!, s.s3Endpoint, s.s3Region, s.s3AccessKeyId!, s.s3SecretAccessKey!, s.signedUrlTtlSec);
  }
  return new LocalStorage(s.localDir);
}
