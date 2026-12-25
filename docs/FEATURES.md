# Funcionalidades

## Terminadas (fase 1)

**Cuenta y seguridad**
- Registro con nombre, ID de KIVORA (@handle), email, contraseña y fecha de nacimiento; edad mínima configurable.
- Inicio de sesión con email o ID; contraseñas con Argon2id; tokens con rotación; almacenamiento seguro en el móvil.
- Dispositivos vinculados: ver y cerrar sesiones (efecto inmediato, también en el WebSocket).
- Perfil editable (nombre, biografía, color), perfil público o privado.
- Exportación de datos y borrado de cuenta.
- Límite de peticiones por usuario/IP.

**PRIVATE**
- Contactos por ID de KIVORA, alias, contactos mutuos; sin teléfono.
- Chats individuales (solo con contactos) y grupos (hasta 256) con propietario/admins/miembros.
- Mensajes de texto en tiempo real, «escribiendo…», no leídos, paginación.
- Responder, editar (marcado «editado») y borrar para todos.
- Bloqueo de usuarios.
- Mensajes de sistema en grupos (creación, altas, bajas, cambios de nombre).

**WORLD**
- Perfiles públicos con seguidores/seguidos, intereses y biografía.
- Seguir / dejar de seguir; aviso en tiempo real al seguido.
- Búsqueda de personas; descubrimiento por intereses que no ordena por número de seguidores (una cuenta nueva aparece igual).

**RETRO**
- Identidad visual propia de 1999 (ventanas biseladas, fuente monoespaciada, pantalla CRT).
- Verificación de mayoría de edad (admin / dev), aplicada en servidor.
- Nick único y color; anonimato frente a otros usuarios.
- 18 salas oficiales; búsqueda, categorías, idioma, número de conectados.
- Creación de salas: nombre, descripción, categoría, idioma, pública/privada, contraseña, aforo, normas, duración (temporal/permanente), código de invitación.
- Chat en tiempo real, lista de conectados, entradas/salidas, acciones `/me`, respuestas, menciones resaltadas, emoticonos clásicos.
- Moderadores, silenciar, expulsión temporal, nombrar moderadores, bloqueo personal, denuncias con copia, antiflood, retención limitada.

**Plataforma**
- Selector de universos, hoja de ruta honesta dentro de la app, configuración del servidor en la app.
- Panel de moderación para administradores.
- CI con pruebas y compilación de APK; Docker y docker-compose.

## Terminadas (fase 2, parte 1)

**Multimedia en PRIVATE**
- Fotos (galería o cámara), vídeos (galería o grabación, hasta 3 min), documentos y archivos, con pie de foto opcional.
- Notas de voz grabadas en el chat (AAC), con reproductor y barra de progreso.
- El servidor detecta el tipo real por el contenido (no por la extensión) y rechaza ejecutables y APK. El límite de tamaño es configurable (25 MB por defecto).
- Solo los miembros de la conversación pueden descargar un adjunto. Borrar el mensaje borra el archivo, y las subidas que no se llegan a enviar se eliminan a las 24 h.
- Almacenamiento intercambiable: disco local o S3 compatible (Cloudflare R2, AWS S3, MinIO).

**Llamadas**
- Llamadas y videollamadas 1 a 1 con WebRTC: sonando, aceptar o rechazar, silenciar, apagar la cámara, cambiar de cámara y altavoz.
- La llamada se marca como ocupado, perdida (45 s) o rechazada, y queda en el chat con su duración. Tocarla devuelve la llamada.
- Si se descuelga en un dispositivo, los demás dejan de sonar.
- STUN configurable y TURN con credenciales temporales: Cloudflare Realtime TURN (gestionado) o coturn propio.

**Notificaciones**
- Avisos locales de mensajes y llamadas mientras la app sigue en segundo plano. Por defecto no muestran el texto, solo quién escribe (se puede cambiar en Perfil).
- Push con la app cerrada (Firebase Cloud Messaging): implementado en servidor y app. Se activa al configurar un proyecto Firebase propio (cuenta de servicio en el servidor y 4 variables en GitHub para compilar la APK).

**Traducción**
- Traducir un mensaje concreto bajo demanda, al idioma elegido en Perfil. Solo se envía al proveedor el texto que pides traducir.
- Proveedores reales: DeepL o LibreTranslate. Si no hay ninguno configurado, la opción no aparece.

## Pendientes

| Fase | Funcionalidad |
|---|---|
| 1+ | Verificación de email y recuperación de contraseña (necesita proveedor de correo) · proveedor externo de verificación de edad · bloqueo biométrico de la app y de chats · carpetas y mensajes fijados · reacciones · mensajes temporales |
| 2 | Cifrado de extremo a extremo (libsignal) · llamadas de grupo y compartir pantalla (LiveKit) · transcripción de notas de voz · miniaturas de vídeo · ubicación voluntaria · encuestas, eventos y calendario compartido · stickers y GIF |
| 3 | Shorts, canales, comunidades, LIVE (directos, regalos, clips, programación), suscripciones, insignias, estadísticas |
| 4 | KIVORA AI: asistente, voz, memoria configurable, resúmenes autorizados, subtítulos, moderación configurable, herramientas de creadores |
| 5 | Pagos, regalos, monetización de creadores, Vault, miniaplicaciones, herramientas comerciales |

## Número de teléfono y agenda (fase 2.2)

- ✅ Verificación del número enviando un código por WhatsApp (sin SMS, opción gratuita). Necesita configurar la cuenta de Meta: ver PHONE_VERIFICATION.md.
- ✅ Número obligatorio al entrar cuando la verificación está activada en el servidor.
- ✅ "Buscar en mi agenda": quién de tus contactos usa KIVORA (con aviso y permiso), añadirlo o invitarlo por SMS.
- ✅ Ajuste "Que me encuentren por mi número".
- ⏳ Pendiente: activar en el servidor real (falta el número de KIVORA y la cuenta de Meta).
