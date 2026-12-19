# Configuración de servidores (producción)

## Prueba rápida desde el móvil: Render (gratis)

Sin ordenador: todo se hace desde el navegador del móvil.

1. Abre https://render.com/deploy?repo=https://github.com/chemagb-debug/kivora
2. Regístrate en Render con **GitHub** y concede acceso al repositorio `kivora`.
3. Render lee `render.yaml` y propone crear `kivora-api` y `kivora-db` (plan Free). En `ADMIN_EMAILS` escribe el email con el que te registrarás en la app.
4. Pulsa **Deploy Blueprint** y espera a que `kivora-api` quede en verde (5–10 min la primera vez).
5. Copia la URL del servicio (p. ej. `https://kivora-api-xxxx.onrender.com`) y ponla en la app: icono de servidor → «Guardar y probar».

Limitaciones: el servicio se duerme tras 15 min sin uso (la primera petición tarda ~1 min) y la base de datos gratuita caduca a los 30 días. Para RETRO, regístrate con el email de `ADMIN_EMAILS`, solicita la verificación de edad y apruébala tú mismo en Perfil → Panel de moderación.

## Opción recomendada para empezar: un VPS en la UE

Un VPS con 2–4 vCPU y 4–8 GB de RAM soporta cómodamente la fase 1 (miles de usuarios). Proveedores europeos (RGPD): Hetzner, OVHcloud, Scaleway.

### Pasos

1. **Crear el servidor** con Ubuntu 24.04 y acceso por clave SSH. Abrir solo los puertos 22, 80 y 443.
2. **Instalar Docker**: `curl -fsSL https://get.docker.com | sh`
3. **Clonar el repositorio** y crear `.env` a partir de `.env.compose.example` con:
   ```
   NODE_ENV=production
   POSTGRES_PASSWORD=<aleatoria y larga>
   JWT_SECRET=<openssl rand -base64 48>
   AGE_VERIFICATION_PROVIDER=admin
   ADMIN_EMAILS=tu-email@dominio.com
   ```
   (`dev` está prohibido en producción: el servidor se niega a arrancar.)
4. **Quitar la publicación del puerto 8080** a Internet en `docker-compose.yml` (`127.0.0.1:8080:8080`) y poner delante un proxy con HTTPS. Con **Caddy** (certificados automáticos de Let's Encrypt):
   ```
   # /etc/caddy/Caddyfile
   api.tudominio.com {
       reverse_proxy 127.0.0.1:8080
   }
   ```
   Caddy gestiona también WebSocket (`/ws`) sin configuración extra.
5. **DNS**: registro A de `api.tudominio.com` a la IP del servidor.
6. `docker compose up -d --build` y comprobar `https://api.tudominio.com/health`.
7. Compilar la APK con `--dart-define=KIVORA_SERVER=https://api.tudominio.com` (o la variable `KIVORA_SERVER_URL` en GitHub).

### Copias de seguridad

```bash
# diaria, conservar 14 días (cron)
docker compose exec -T db pg_dump -U kivora -Fc kivora > /backups/kivora-$(date +%F).dump
find /backups -name 'kivora-*.dump' -mtime +14 -delete
```

Sube las copias cifradas a un almacenamiento de objetos externo (p. ej. con `rclone`). Prueba la restauración con `pg_restore` al menos una vez al mes.

### Mantenimiento

- Actualizaciones: `git pull && docker compose up -d --build` (las migraciones se aplican al arrancar).
- Logs: `docker compose logs -f api` (JSON, aptos para Loki / Grafana / Better Stack).
- Monitorización mínima: comprobar `/health` cada minuto (Uptime Kuma, Better Stack…).

## Alternativa sin administrar servidores

Backend en una plataforma de contenedores (Railway, Render, Fly.io, Google Cloud Run con WebSockets activados) y PostgreSQL gestionado (Neon, Supabase, Railway, Cloud SQL). El backend solo necesita las variables de `backend/.env.example` y el `Dockerfile` de `backend/`.

## Variables de entorno

Ver `backend/.env.example`. Ninguna clave va en el código.

| Variable | Obligatoria | Descripción |
|---|---|---|
| `DATABASE_URL` | sí | Conexión a PostgreSQL |
| `JWT_SECRET` | sí | ≥32 caracteres en producción |
| `RETRO_ANON_SECRET` | no | Secreto de los identificadores anónimos de RETRO |
| `AGE_VERIFICATION_PROVIDER` | no | `admin` (por defecto), `dev` (solo pruebas), `none` |
| `ADMIN_EMAILS` | no | Emails que serán administradores al registrarse |
| `MIN_REGISTRATION_AGE` | no | 14 por defecto (España) |
| `RETRO_MESSAGE_RETENTION_DAYS` | no | 7 por defecto |
| `ACCESS_TOKEN_TTL_SEC` / `REFRESH_TOKEN_TTL_DAYS` | no | 900 / 60 |
| `AUTH_RATE_LIMIT_PER_MIN` | no | Intentos de login/registro por minuto (10) |
| `CORS_ORIGIN` | no | `*` o lista separada por comas |
