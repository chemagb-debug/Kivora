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

export function message(m: any) {
  return {
    id: m.id,
    conversationId: m.conversation_id,
    senderId: m.sender_id,
    kind: m.kind,
    body: m.deleted_at ? '' : m.body,
    deleted: !!m.deleted_at,
    replyTo: m.reply_to_id
      ? { id: m.reply_to_id, senderId: m.reply_sender_id ?? null, body: m.reply_deleted_at ? '' : (m.reply_body ?? '') }
      : null,
    createdAt: m.created_at,
    editedAt: m.edited_at,
  };
}
