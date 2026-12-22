import { fileTypeFromFile } from 'file-type';

export type FileKind = 'image' | 'video' | 'audio' | 'file';

/** Tipos permitidos. El tipo se detecta por el contenido (bytes mágicos), no por lo que declara el cliente. */
const SNIFFED: Record<string, FileKind> = {
  'image/jpeg': 'image', 'image/png': 'image', 'image/gif': 'image', 'image/webp': 'image', 'image/heic': 'image', 'image/heif': 'image', 'image/avif': 'image',
  'video/mp4': 'video', 'video/quicktime': 'video', 'video/webm': 'video', 'video/3gpp': 'video', 'video/x-matroska': 'video',
  'audio/mp4': 'audio', 'audio/x-m4a': 'audio', 'audio/aac': 'audio', 'audio/aac-adts': 'audio', 'audio/mpeg': 'audio', 'audio/ogg': 'audio', 'audio/opus': 'audio',
  'audio/wav': 'audio', 'audio/x-wav': 'audio', 'audio/webm': 'audio', 'audio/amr': 'audio', 'audio/flac': 'audio', 'audio/x-flac': 'audio',
  'application/pdf': 'file', 'application/zip': 'file', 'application/epub+zip': 'file', 'application/x-7z-compressed': 'file',
  'application/vnd.openxmlformats-officedocument.wordprocessingml.document': 'file',
  'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet': 'file',
  'application/vnd.openxmlformats-officedocument.presentationml.presentation': 'file',
  'application/vnd.oasis.opendocument.text': 'file', 'application/vnd.oasis.opendocument.spreadsheet': 'file',
  'application/x-cfb': 'file', // .doc/.xls antiguos
};

/** Ejecutables y similares: se rechazan aunque se declaren como otra cosa. */
const BLOCKED = new Set([
  'application/x-msdownload', 'application/x-elf', 'application/x-mach-binary', 'application/vnd.android.package-archive',
  'application/x-sh', 'application/x-executable', 'application/java-archive',
]);

/** Ficheros de texto sin bytes mágicos: se aceptan solo con estas extensiones y se sirven como texto plano/descarga. */
const TEXT_EXT: Record<string, string> = { txt: 'text/plain', csv: 'text/csv', md: 'text/markdown', json: 'application/json' };

export interface Detected { mime: string; kind: FileKind }

export async function detectFile(tmpPath: string, originalName: string, declaredKind?: FileKind): Promise<Detected | null> {
  const ft = await fileTypeFromFile(tmpPath);
  const ext = (originalName.split('.').pop() ?? '').toLowerCase();
  if (ft) {
    if (BLOCKED.has(ft.mime)) return null;
    // .apk y .jar se detectan como zip: se rechazan por extensión
    if (ft.mime === 'application/zip' && ['apk', 'jar', 'xapk', 'aab'].includes(ext)) return null;
    let kind = SNIFFED[ft.mime];
    if (!kind) return null;
    // Notas de voz grabadas en m4a/webm se detectan como vídeo contenedor: respeta "audio" si el cliente lo pide.
    if (declaredKind === 'audio' && (ft.mime === 'video/mp4' || ft.mime === 'video/webm')) {
      return { mime: ft.mime === 'video/mp4' ? 'audio/mp4' : 'audio/webm', kind: 'audio' };
    }
    if (declaredKind === 'file') kind = 'file';
    return { mime: ft.mime, kind };
  }
  if (TEXT_EXT[ext]) return { mime: TEXT_EXT[ext], kind: 'file' };
  return null;
}

export function sanitizeName(name: string) {
  return name.replace(/[\u0000-\u001f\u007f/\\]/g, '_').slice(0, 180) || 'archivo';
}
