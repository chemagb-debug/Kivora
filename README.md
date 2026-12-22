# KIVORA — Everything. Connected.

<img src="docs/img/icon.png" width="96" align="right" />

Superaplicación de comunicación con tres universos conectados por una misma cuenta:

- **PRIVATE**: contactos por ID de KIVORA (sin teléfono), chats individuales y grupos en tiempo real.
- **WORLD**: perfiles públicos, seguidores y descubrimiento que no premia a quien ya tiene más seguidores.
- **RETRO**: salas de chat anónimas al estilo de 1999, solo para mayores de 18 años con verificación.

Incluye la **fase 1** (aplicación base) y la **fase 2, parte 1** (fotos, vídeos, archivos, notas de voz, llamadas y videollamadas 1 a 1, notificaciones y traducción opcional). Todo lo que aparece como funcional en la app tiene backend real detrás; lo que aún no existe se muestra marcado como «Fase N» y nunca simula funcionar.

| Bienvenida | Universos | Private | Grupo en tiempo real |
|---|---|---|---|
| ![](docs/img/01_welcome.png) | ![](docs/img/03_hub.png) | ![](docs/img/04_private.png) | ![](docs/img/06_group_realtime.png) |

| World | Perfil público | Salas RETRO | Sala RETRO |
|---|---|---|---|
| ![](docs/img/08_world.png) | ![](docs/img/13_world_profile.png) | ![](docs/img/09_retro_rooms.png) | ![](docs/img/10_retro_room.png) |

## Estructura

```
backend/   API REST + WebSocket (Node 22, TypeScript, Fastify, PostgreSQL)
app/       Aplicación Flutter (Android; preparada para iOS y web)
docs/      Documentación técnica
.github/   CI: pruebas del backend, análisis/pruebas de la app y compilación de la APK
docker-compose.yml   Entorno local: PostgreSQL + backend
```

## Arranque rápido

```bash
cp .env.compose.example .env      # rellena POSTGRES_PASSWORD y JWT_SECRET
docker compose up -d --build      # API en http://localhost:8080
```

Instala la APK (ver [docs/INSTALL.md](docs/INSTALL.md)), pulsa el icono de servidor en la pantalla de bienvenida y escribe la dirección del backend (`http://IP-DE-TU-PC:8080` si el móvil está en tu Wi-Fi).

## Documentación

| Documento | Contenido |
|---|---|
| [ARCHITECTURE.md](docs/ARCHITECTURE.md) | Arquitectura, decisiones técnicas y evolución por fases |
| [INSTALL.md](docs/INSTALL.md) | Desarrollo local, compilación e instalación de la APK |
| [SERVERS.md](docs/SERVERS.md) | Despliegue en producción |
| [API.md](docs/API.md) | Referencia REST y WebSocket |
| [AGE_VERIFICATION.md](docs/AGE_VERIFICATION.md) | Verificación de mayoría de edad para RETRO |
| [EXTERNAL_APIS.md](docs/EXTERNAL_APIS.md) | Servicios externos necesarios por fase |
| [COSTS.md](docs/COSTS.md) | Presupuesto mensual estimado |
| [TESTING.md](docs/TESTING.md) | Pruebas automáticas y guion de pruebas manuales |
| [FEATURES.md](docs/FEATURES.md) | Funcionalidades terminadas y pendientes |

## Seguridad

No hay contraseñas ni claves en el repositorio. Toda la configuración sensible va en variables de entorno (`backend/.env.example`).
