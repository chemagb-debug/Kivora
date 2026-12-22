# Arquitectura de KIVORA

## Visión general

```
┌──────────────────────┐        HTTPS (REST)         ┌──────────────────────────────┐
│  App Flutter         │ ──────────────────────────▶ │  Backend Node 22 / Fastify    │
│  (Android, iOS, web) │ ◀────────────────────────── │  - Auth (JWT + refresh)       │
│                      │      WSS (tiempo real)      │  - PRIVATE / WORLD / RETRO    │
│  Private · World ·   │ ◀═════════════════════════▶ │  - Hub WebSocket              │
│  Retro · Perfil      │                             │  - Moderación y denuncias     │
└──────────────────────┘                             └───────────────┬──────────────┘
                                                                     │ SQL
                                                             ┌───────▼────────┐
                                                             │ PostgreSQL 16  │
                                                             └────────────────┘
```

Fases siguientes añaden (sin rehacer lo anterior): almacenamiento de objetos + CDN (multimedia), LiveKit (llamadas y directos), FCM (push), Redis (escalado horizontal del tiempo real) y una capa de proveedores de IA.

## Decisiones técnicas

| Área | Elección | Motivo |
|---|---|---|
| App | **Flutter 3.50** (Material desacoplado en `material_ui`) | Un código para Android, iOS y web; rendimiento nativo; diseño propio sin depender de los widgets del sistema. |
| Estado app | `provider` + `ChangeNotifier` | Simple y suficiente para la fase 1; migrable a Riverpod si crece. |
| Backend | **Node 22 + TypeScript + Fastify 5** | Muy rápido, tipado, ecosistema enorme de SDKs (pagos, IA, LiveKit). Monolito modular: cada universo es un módulo de rutas. |
| Base de datos | **PostgreSQL 16** | Relacional, robusto, búsqueda de texto, JSONB; migraciones SQL versionadas en `backend/migrations`. |
| Tiempo real | **WebSocket** propio (`@fastify/websocket`) | Un único socket por dispositivo para chats, salas RETRO, avisos de escritura y eventos. |
| Contraseñas | **Argon2id** (`@node-rs/argon2`) | Recomendación actual de OWASP. |
| Sesiones | JWT de acceso (15 min) + refresh token opaco rotatorio (60 días) guardado **hasheado** | Permite listar y cerrar dispositivos al instante (cada petición comprueba que la sesión sigue viva). |
| Validación | `zod` | Cada entrada de la API se valida antes de tocar la base de datos. |
| Almacenamiento seguro en el móvil | `flutter_secure_storage` (Android Keystore) | El refresh token nunca queda en texto plano. |

## Módulos del backend

| Archivo | Responsabilidad |
|---|---|
| `src/routes/auth.ts` | Registro (edad mínima), login, refresco con rotación, logout |
| `src/routes/me.ts` | Perfil, dispositivos vinculados, exportación (RGPD art. 20) y borrado de cuenta (art. 17) |
| `src/routes/contacts.ts` | Contactos por ID de KIVORA y bloqueos |
| `src/routes/conversations.ts` | Chats individuales y grupos: mensajes, respuestas, edición, borrado, roles, no leídos |
| `src/routes/world.ts` | Perfiles públicos, seguidores, intereses y descubrimiento |
| `src/routes/retro.ts` + `src/retro.ts` | Nicks, salas oficiales y de usuario, invitaciones, denuncias, bloqueos, retención |
| `src/routes/age.ts` | Verificación de mayoría de edad con proveedores intercambiables |
| `src/routes/admin.ts` | Cola de verificaciones y denuncias |
| `src/realtime/hub.ts` | Conexiones, presencia RETRO, antiflood, moderación en vivo |

## Privacidad por diseño

- Nadie ve el email, el teléfono (no se pide) ni la fecha de nacimiento de otro usuario.
- En RETRO los demás solo ven **nick, color y un identificador opaco** (HMAC del id de usuario con un secreto del servidor). El anonimato es frente a otros usuarios; el servidor sí puede vincular para atender denuncias y requerimientos legales.
- Los mensajes de RETRO se borran automáticamente a los `RETRO_MESSAGE_RETENTION_DAYS` días (7 por defecto) y las salas temporales al caducar.
- Las denuncias guardan una copia del mensaje denunciado para revisión humana.
- Exportación y borrado de cuenta desde la app.

## Multimedia y llamadas (fase 2)

- **Adjuntos**: la app sube el archivo (`multipart`) a la conversación y después envía el mensaje con `fileId`. El servidor detecta el tipo por los bytes mágicos (`file-type`), guarda en `Storage` (local o S3) bajo `c/<conversación>/<archivo>` y registra metadatos en `files`. La descarga exige ser miembro; con S3 se responde con una URL firmada de 5 minutos y la app la pide sin enviar el token. Un *trigger* de PostgreSQL encola en `storage_deletions` cualquier archivo borrado (también por cascada) y un proceso periódico lo elimina del almacenamiento.
- **Llamadas**: el servidor solo hace señalización (`call.invite/accept/reject/end/signal` por el WebSocket existente) y guarda el historial en `calls`. Audio y vídeo van entre dispositivos con DTLS-SRTP (obligatorio en WebRTC). Si la red no permite conexión directa, se usa un TURN con credenciales temporales: generadas por la API de Cloudflare Realtime TURN o, con coturn propio, por HMAC (*TURN REST API*). Ningún secreto de TURN llega a la app. Las llamadas de grupo se harán con un SFU (LiveKit) porque la malla P2P no escala más allá de 3–4 personas.
- **Notificaciones**: con la app viva en segundo plano se usan avisos locales a partir del WebSocket. Para la app cerrada, el servidor envía mensajes FCM de datos solo a usuarios sin conexión, sin el texto salvo que el usuario lo active; la app los muestra desde un manejador en segundo plano. Firebase se inicializa con opciones pasadas al compilar (`--dart-define`), sin plugin de Gradle ni `google-services.json` en el repositorio.

## Cifrado de extremo a extremo (pendiente)

Hoy los mensajes viajan cifrados por TLS y se guardan en el servidor. La app lo indica claramente en cada chat. **No se presenta como cifrado de extremo a extremo.**

Plan:
1. Protocolo **Signal** (X3DH/PQXDH + Double Ratchet) mediante `libsignal` (auditado, mantenido por Signal), expuesto a Flutter por FFI.
2. El servidor pasa a almacenar solo paquetes de claves públicas por dispositivo y mensajes cifrados.
3. Grupos con *Sender Keys*; evaluación de **MLS (RFC 9420)** para grupos grandes.
4. Verificación de dispositivos por número de seguridad / QR.
5. La IA solo podrá procesar contenido que el usuario envíe expresamente desde su dispositivo.

## Escalado

| Usuarios activos | Cambio |
|---|---|
| Hasta ~5.000 conectados | 1 instancia del backend + PostgreSQL (configuración actual) |
| Más | Varias instancias tras un balanceador con *sticky sessions* para WebSocket, y **Redis Pub/Sub** (o NATS) para repartir eventos entre instancias. El `Hub` está aislado precisamente para sustituir el reparto local sin tocar las rutas. |
| Multimedia | Subida directa del móvil a almacenamiento de objetos con URL prefirmada; CDN delante; transcodificación asíncrona. |
| Base de datos | Réplicas de lectura; particionado de `messages` por fecha cuando supere decenas de millones de filas. |

## IA con proveedores intercambiables (fase 4)

Una interfaz `AiProvider` (chat, transcripción, traducción, imagen, moderación) con adaptadores por proveedor (Anthropic Claude, OpenAI, Google, modelos abiertos vía vLLM/Ollama). El usuario elige qué contenido autoriza a procesar; nada de conversaciones privadas por defecto. La app muestra la sección AI como «Fase 4» y no simula respuestas.
