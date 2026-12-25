import { ageFromBirthDate } from './auth.js';

export function selfUser(u: any) {
  return {
    id: u.id,
    kivoraId: u.kivora_id,
    email: u.email,
    displayName: u.display_name,
    bio: u.bio,
    avatarColor: u.avatar_color,
    isPublic: u.is_public,
    isAdmin: u.is_admin,
    isAdult: ageFromBirthDate(u.birth_date) >= 18,
    ageVerified: !!u.age_verified_at,
    preferredLanguage: u.preferred_language ?? 'es',
    phone: u.phone_e164 ?? null,
    phoneVerified: !!u.phone_verified_at,
    phoneDiscoverable: u.phone_discoverable ?? true,
    notifyPreviews: !!u.notify_previews,
    createdAt: u.created_at,
  };
}

/** Lo que otros usuarios pueden ver. Nunca email, fecha de nacimiento ni teléfono. */
export function publicUser(u: any) {
  return {
    id: u.id,
    kivoraId: u.kivora_id,
    displayName: u.display_name,
    bio: u.bio,
    avatarColor: u.avatar_color,
  };
}

export function serializeFile(f: any) {
  return {
    id: f.id,
    kind: f.kind,
    mime: f.mime,
    size: Number(f.size_bytes),
    name: f.original_name,
    durationMs: f.duration_ms ?? null,
    width: f.width ?? null,
    height: f.height ?? null,
    url: `/v1/files/${f.id}`,
  };
}

export function message(m: any) {
  const deleted = !!m.deleted_at;
  const file = !deleted && m.file_id && m.f_id
    ? serializeFile({
        id: m.f_id, kind: m.f_kind, mime: m.f_mime, size_bytes: m.f_size_bytes, original_name: m.f_original_name,
        duration_ms: m.f_duration_ms, width: m.f_width, height: m.f_height,
      })
    : null;
  return {
    id: m.id,
    conversationId: m.conversation_id,
    senderId: m.sender_id,
    kind: m.kind,
    body: m.deleted_at ? '' : m.body,
    deleted,
    file,
    meta: deleted ? null : (m.meta ?? null),
    replyTo: m.reply_to_id
      ? { id: m.reply_to_id, senderId: m.reply_sender_id ?? null, kind: m.reply_kind ?? 'text', body: m.reply_deleted_at ? '' : (m.reply_body ?? '') }
      : null,
    createdAt: m.created_at,
    editedAt: m.edited_at,
  };
}
