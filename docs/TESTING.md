# Pruebas funcionales

## Automáticas

### Backend: 21 pruebas de integración contra PostgreSQL real

```bash
cd backend
TEST_DATABASE_URL=postgres://usuario:clave@localhost:5432/kivora_test npm test
```

> Atención: las pruebas **borran y recrean** el esquema de la base de datos de pruebas. No uses la de producción.

| Archivo | Qué comprueba |
|---|---|
| `test/api.test.ts` | Registro, login por email o ID, rotación de refresh token, revocación inmediata de dispositivos, logout, edad mínima, validación, que los perfiles públicos no expongan email ni fecha de nacimiento, exportación y borrado de cuenta. Contactos, chat directo (solo con contactos), mensajes en tiempo real por WebSocket, no leídos, responder, editar (solo el autor), borrar, aislamiento entre usuarios, bloqueos, grupos (crear, permisos de admin, salir, herencia de propietario). WORLD: búsqueda, descubrimiento de una cuenta nueva con 0 seguidores, seguir/dejar de seguir, perfil privado. |
| `test/phase2.test.ts` | Subida de una imagen real, envío, descarga por miembros, descarga parcial (rangos), 404 para quien no es miembro y 401 sin token; no reenviar el mismo archivo; borrado físico al borrar el mensaje; detección por contenido (un ELF disfrazado de .jpg se rechaza), límite de tamaño; `server-info` honesto; traducción desactivada responde 501; token push y preferencias. Llamadas: señalización completa de videollamada (invitar, sonar, aceptar, oferta, candidato ICE, colgar), un tercero no puede inyectar señales, registro de la llamada en el chat, perdida por tiempo, ocupado, rechazada, y llamadas de grupo no disponibles. |
| `test/retro.test.ts` | Las 18 salas oficiales; bloqueo de menores y de adultos sin verificar (también por WebSocket); nicks únicos; anonimato (ni id ni email en los eventos); chat en tiempo real, acciones `/me`, respuestas, presencia; bloqueo personal; denuncias con copia; antiflood; permisos de moderación; silenciar; expulsión temporal; nombrar moderadores; salas privadas con invitación y contraseña; aforo; verificación por administrador; prohibición del modo `dev` en producción. |

### App: 9 pruebas + análisis estático

```bash
cd app
flutter analyze
flutter test
```

Modelos (conversaciones, mensajes, adjuntos, llamadas, RETRO), vistas previas multimedia, URL del WebSocket, hoja de ruta (AI marcada como no conectada) y widgets (ventana RETRO, avatar).

### Prueba de punta a punta (realizada el 19/12/2026)

La app compilada se ejecutó contra el backend real con datos de prueba y se verificaron: inicio de sesión, indicador de tiempo real, lista de chats con no leídos, envío de mensajes, recepción instantánea de mensajes de otros usuarios con cita, contactos, WORLD (descubrimiento y perfil), lista de salas RETRO con conectados, entrada en «La Cafetería», historial, envío de mensajes y lista de conectados. Las capturas están en `docs/img/`. Esta prueba destapó y corrigió un fallo: la pantalla de sala se quedaba en «Conectando…».

## Guion de pruebas manuales en el móvil (2 teléfonos o teléfono + emulador)

1. **Registro**: crear cuenta A (adulta) y cuenta B. Comprobar que un nacimiento con menos de 14 años se rechaza.
2. **Contactos**: en A, Private → Contactos → añadir `@idDeB`. Abrir chat.
3. **Tiempo real**: enviar desde A; debe aparecer en B al instante sin recargar. Ver «escribiendo…».
4. **Responder / editar / borrar**: mantener pulsado un mensaje.
5. **Grupos**: crear grupo con B, cambiar nombre, hacer admin, salir.
6. **Bloqueo**: B bloquea a A desde el perfil; A no puede escribir.
7. **Dispositivos**: iniciar sesión con A en otro móvil; desde el primero, Perfil → Dispositivos → Cerrar. El segundo vuelve a la bienvenida.
8. **WORLD**: elegir intereses, buscar a B, seguir, ver contador.
9. **RETRO**: con A, verificar edad (modo según servidor), elegir nick y color, entrar en «La Cafetería», escribir, usar `/me saluda`, emoticonos, responder.
10. **Moderación**: A crea una sala privada con contraseña; B entra con la contraseña. A silencia y expulsa a B; B ve el aviso y no puede volver hasta que pase el tiempo.
11. **Denuncia**: B denuncia un mensaje; el administrador lo ve en Perfil → Panel de moderación.
12. **Privacidad**: Perfil → Exportar mis datos; Eliminar cuenta.

### Fase 2
13. **Fotos y vídeos**: en un chat, botón ⊕ → foto de la galería, hacer foto, vídeo. B la ve, la abre a pantalla completa y reproduce el vídeo.
14. **Archivos**: ⊕ → Documento (PDF). B lo abre con su visor de PDF.
15. **Nota de voz**: con el campo vacío, pulsar el micrófono, hablar y enviar. B la reproduce y avanza con la barra.
16. **Llamada**: en un chat individual, icono de teléfono. B acepta; probar silenciar y altavoz; colgar. En el chat aparece «Llamada de voz · m:ss».
17. **Videollamada**: icono de cámara; girar cámara; apagar cámara. Probar también rechazar y no contestar (se marca perdida a los 45 s).
18. **Notificaciones**: dejar B en segundo plano (no cerrada) y escribirle desde A: aparece el aviso sin el texto. Activar «Mostrar el texto en las notificaciones» y repetir.
19. **Traducción** (solo si el servidor tiene proveedor): mantener pulsado un mensaje → Traducir.

> Si las llamadas se quedan en «Conectando…» con datos móviles, falta un servidor TURN (ver `SERVERS.md`).
