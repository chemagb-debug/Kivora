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

## Pendientes

| Fase | Funcionalidad |
|---|---|
| 1+ | Verificación de email y recuperación de contraseña (necesita proveedor de correo) · proveedor externo de verificación de edad · bloqueo biométrico de la app y de chats · carpetas y mensajes fijados · reacciones · mensajes temporales |
| 2 | Cifrado de extremo a extremo (libsignal) · notas de voz y transcripción · fotos, vídeos, archivos originales · ubicación voluntaria · llamadas, videollamadas, grupales y compartir pantalla · notificaciones push · traducción automática · encuestas, eventos y calendario compartido · stickers y GIF |
| 3 | Shorts, canales, comunidades, LIVE (directos, regalos, clips, programación), suscripciones, insignias, estadísticas |
| 4 | KIVORA AI: asistente, voz, memoria configurable, resúmenes autorizados, subtítulos, moderación configurable, herramientas de creadores |
| 5 | Pagos, regalos, monetización de creadores, Vault, miniaplicaciones, herramientas comerciales |
