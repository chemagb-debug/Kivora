import type { Config } from './config.js';
import { ApiError } from './errors.js';

/**
 * Traducción bajo demanda: solo se envía a un proveedor el texto que el usuario pide traducir.
 * Proveedores reales: DeepL (API Free o Pro) y LibreTranslate (autoalojable).
 * Con TRANSLATION_PROVIDER=none la función está desactivada.
 */
export const LANGUAGES = ['es', 'en', 'fr', 'de', 'it', 'pt', 'ca', 'nl', 'pl', 'ro', 'ar', 'zh', 'ja', 'ko', 'ru', 'uk', 'tr'] as const;
export type Lang = (typeof LANGUAGES)[number];

const DEEPL_TARGET: Partial<Record<Lang, string>> = { en: 'EN-GB', pt: 'PT-PT', zh: 'ZH-HANS' };

export async function translate(cfg: Config, text: string, target: Lang): Promise<{ text: string; detected: string | null }> {
  const t = cfg.translation;
  if (t.provider === 'deepl') {
    if (target === 'ca') throw new ApiError(400, 'unsupported_language', 'Idioma no disponible con este proveedor');
    const res = await fetch(`${t.deeplApiUrl.replace(/\/$/, '')}/v2/translate`, {
      method: 'POST',
      headers: { Authorization: `DeepL-Auth-Key ${t.deeplApiKey}`, 'Content-Type': 'application/json' },
      body: JSON.stringify({ text: [text], target_lang: DEEPL_TARGET[target] ?? target.toUpperCase() }),
      signal: AbortSignal.timeout(10000),
    });
    if (res.status === 456) throw new ApiError(503, 'translation_quota', 'Se ha agotado la cuota de traducción');
    if (!res.ok) throw new ApiError(502, 'translation_failed', 'El servicio de traducción no respondió');
    const j: any = await res.json();
    return { text: j.translations?.[0]?.text ?? '', detected: (j.translations?.[0]?.detected_source_language ?? '').toLowerCase() || null };
  }
  if (t.provider === 'libretranslate') {
    const res = await fetch(`${t.libreUrl.replace(/\/$/, '')}/translate`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ q: text, source: 'auto', target, format: 'text', ...(t.libreApiKey ? { api_key: t.libreApiKey } : {}) }),
      signal: AbortSignal.timeout(10000),
    });
    if (!res.ok) throw new ApiError(502, 'translation_failed', 'El servicio de traducción no respondió');
    const j: any = await res.json();
    return { text: j.translatedText ?? '', detected: j.detectedLanguage?.language ?? null };
  }
  throw new ApiError(501, 'translation_disabled', 'La traducción no está configurada en este servidor');
}
