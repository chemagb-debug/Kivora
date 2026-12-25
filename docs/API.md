# Referencia de la API (v1)

Base: `https://api.tudominio.com`. JSON en peticiones y respuestas. Autenticación: `Authorization: Bearer <accessToken>`.
Errores: `{ "error": { "code": "...", "message": "..." } }` con el código HTTP correspondiente.

## Servidor
| Método | Ruta | Descripción |
|---|---|---|
| GET | `/health` | Estado (comprueba la base de datos) |
| GET | `/v1/server-info` | Versión, fase y funciones realmente disponibles |

## Autenticación
| Método | Ruta | Cuerpo |
|---|---|---|
| POST | `/v1/auth/register` | `email, password (≥8), displayName, kivoraId, birthDate (AAAA-MM-DD), deviceName?` |
| POST | `/v1/auth/login` | `email` (o kivoraId), `password`, `deviceName?` |
| POST | `/v1/auth/refresh` | `refreshToken` → nuevos tokens (el anterior queda invalidado) |
| POST | `/v1/auth/logout` | — |

## Mi cuenta
| Método | Ruta | Descripción |
|---|---|---|
| GET / PATCH | `/v1/me` | Ver / editar `displayName, bio, avatarColor, isPublic` |
| DELETE | `/v1/me` | Borrar cuenta (`password`) |
| GET | `/v1/me/export` | Exportar todos mis datos |
| GET | `/v1/me/sessions` | Dispositivos vinculados |
| DELETE | `/v1/me/sessions/:id` | Cerrar un dispositivo (inmediato) |
| GET / PUT | `/v1/me/interests` | Intereses para WORLD |

## PRIVATE
| Método | Ruta | Descripción |
|---|---|---|
| GET / POST | `/v1/contacts` | Listar / añadir (`kivoraId, alias?`) |
| DELETE | `/v1/contacts/:userId` | Quitar contacto |
| GET / POST | `/v1/blocks` | Listar / bloquear (`userId`) |
| DELETE | `/v1/blocks/:userId` | Desbloquear |
| GET | `/v1/conversations` | Chats con último mensaje y no leídos |
| GET / PATCH | `/v1/conversations/:id` | Ver / editar grupo (`title, description`) |
| POST | `/v1/conversations/direct` | Abrir chat con un contacto (`userId`) |
| POST | `/v1/conversations/group` | Crear grupo (`title, description?, memberIds[]`) |
| POST | `/v1/conversations/:id/members` | Añadir miembros (`userIds[]`) |
| DELETE | `/v1/conversations/:id/members/:userId` | Quitar miembro o salir |
| PUT | `/v1/conversations/:id/members/:userId/role` | `admin` / `member` (solo propietario) |
| GET | `/v1/conversations/:id/messages?before=&limit=` | Historial paginado |
| POST | `/v1/conversations/:id/messages` | Enviar (`body, replyToId?`) |
| POST | `/v1/conversations/:id/read` | Marcar como leído |
| PATCH / DELETE | `/v1/messages/:id` | Editar / borrar para todos |

## WORLD
| Método | Ruta | Descripción |
|---|---|---|
| GET | `/v1/users/search?q=` | Buscar perfiles públicos |
| GET | `/v1/world/discover?interest=` | Descubrimiento personalizado |
| GET | `/v1/world/interests` | Catálogo de intereses |
| GET | `/v1/users/:kivoraId` | Perfil público con contadores |
| POST / DELETE | `/v1/users/:kivoraId/follow` | Seguir / dejar de seguir |
| GET | `/v1/users/:kivoraId/followers` · `/following` | Listas |

## RETRO
| Método | Ruta | Descripción |
|---|---|---|
| GET | `/v1/retro/meta` | Categorías, idiomas y colores |
| GET / PUT | `/v1/retro/me` | Estado de acceso / elegir `nick, color` |
| GET | `/v1/retro/rooms?q=&category=&language=&mine=` | Lista de salas con conectados |
| POST | `/v1/retro/rooms` | Crear (`name, description, category, language, isPrivate, password?, capacity, rules, durationHours?`) |
| GET / DELETE | `/v1/retro/rooms/:id` | Ver / cerrar sala |
| POST | `/v1/retro/rooms/join-by-invite` | `code` |
| GET | `/v1/retro/rooms/:id/messages` | Historial (solo estando dentro) |
| POST | `/v1/retro/reports` | Denunciar (`roomId, messageId? , uid?, reason, details?`) |
| GET / POST / DELETE | `/v1/retro/blocks[/:uid]` | Bloqueo personal por identificador anónimo |

## Adjuntos, llamadas, push y traducción (fase 2)
| Método | Ruta | Notas |
|---|---|---|
| POST | `/v1/conversations/:id/files` | `multipart/form-data`: campos opcionales `kind` (`audio`/`file`) y `durationMs`, después `file`. Devuelve `{file}` |
| POST | `/v1/conversations/:id/messages` | Ahora acepta `fileId` (y `body` opcional como pie) |
| GET | `/v1/files/:id` | Solo miembros. `local`: contenido con `Range`; `s3`: 302 a URL firmada |
| GET | `/v1/calls/ice-servers` | STUN/TURN con credenciales temporales |
| GET | `/v1/calls/history/:conversationId` | Últimas 50 llamadas |
| PUT / DELETE | `/v1/me/push-token` | `token, platform` |
| PATCH | `/v1/me` | Además: `preferredLanguage`, `notifyPreviews` |
| POST | `/v1/messages/:id/translate` | `target` (es, en, fr…). 501 si no hay proveedor |
| GET | `/v1/translate/languages` | |

Los mensajes incluyen `file` (`id, kind, mime, size, name, durationMs, url`) y `meta` (en llamadas: `media, status, durationSec`). `kind` puede ser `text, system, image, video, audio, file, call`.

## Verificación de edad y administración
| Método | Ruta |
|---|---|
| GET | `/v1/age-verification` |
| POST | `/v1/age-verification/start` |
| GET | `/v1/admin/age-verification` |
| POST | `/v1/admin/age-verification/:id/decide` (`approve`) |
| GET | `/v1/admin/reports?status=` |
| PATCH | `/v1/admin/reports/:id` (`status`) |

## WebSocket `/ws`

Primer mensaje: `{"type":"auth","token":"<accessToken>"}` → `{"type":"ready"}`.

**Cliente → servidor**

| type | Campos |
|---|---|
| `ping` | — |
| `typing` | `conversationId` |
| `retro.join` | `roomId, password?, inviteCode?` |
| `retro.leave` | `roomId` |
| `retro.say` | `roomId, body, replyToId?` (`/me ...` = acción) |
| `retro.mod` | `roomId, action (kick|mute|unmute|op|deop), targetUid, minutes?, reason?` |
| `call.invite` | `conversationId, media (audio|video)` (solo chats individuales) |
| `call.accept` / `call.reject` / `call.end` | `callId` |
| `call.signal` | `callId, data` (`{sdp:{type,sdp}}` o `{candidate:{candidate,sdpMid,sdpMLineIndex}}`) |

**Servidor → cliente**: `chat.message`, `chat.message.updated`, `chat.conversation.updated`, `chat.typing`, `retro.joined`, `retro.message`, `retro.presence`, `retro.users`, `retro.sanction`, `retro.closed`, `world.follow`, `age.verification`, `call.ringing`, `call.incoming`, `call.accepted`, `call.signal`, `call.ended` (`reason`: hangup, rejected, missed, cancelled, busy, disconnected, answered_elsewhere), `error`.

## Teléfono y agenda

| Método | Ruta | Descripción |
|---|---|---|
| GET | `/v1/phone/status` | `{phone, verified, discoverable, provider, required}` |
| POST | `/v1/phone/challenge` | Crea un código. Devuelve `{provider, code, text, whatsappUrl, expiresInSec}`. 501 si no hay proveedor |
| POST | `/v1/phone/dev-verify` | `{phone}` solo con el proveedor `dev` |
| GET/POST | `/v1/webhooks/whatsapp` | Webhook de Meta (verificación del token y avisos firmados) |
| POST | `/v1/contacts/discover` | `{phones: [E.164]}` (máx. 3000) → `{matches: [{phone, isContact, user}]}`. No se guarda nada |

Evento en tiempo real: `phone.verified {phone}`. `PATCH /v1/me` acepta `phoneDiscoverable`.
