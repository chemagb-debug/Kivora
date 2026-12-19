# Verificación de mayoría de edad (KIVORA RETRO)

RETRO es solo para mayores de 18 años. Un botón «tengo 18 años» no es suficiente, así que el acceso tiene dos capas:

1. **Fecha de nacimiento declarada** al registrarse. Filtra a menores declarados (que tampoco pueden registrarse por debajo de `MIN_REGISTRATION_AGE`), pero nunca basta por sí sola.
2. **Verificación por un proveedor**. Solo se guarda el resultado (verificado sí/no, método y fecha). Ningún documento llega a KIVORA ni se muestra a otros usuarios.

Sin verificación no se puede elegir nick, ni entrar en salas, ni leer su historial (lo comprueba el servidor, no solo la app).

## Proveedores implementados

| Valor | Uso | Comportamiento |
|---|---|---|
| `admin` | Pilotos cerrados | El usuario solicita verificación; un administrador la aprueba o rechaza desde el panel de moderación de la app tras comprobarlo por un canal seguro. |
| `dev` | Solo pruebas | Aprobación automática, marcada como `dev_test_only`. El servidor **no arranca** con este modo si `NODE_ENV=production`. |
| `none` | — | RETRO cerrado. |

## Integración prevista en producción (necesita contrato)

Opciones compatibles con el enfoque europeo de privacidad (doble anonimato, mínimo de datos):

- **App europea de verificación de edad / EUDI Wallet**: el usuario presenta una prueba «mayor de 18» sin revelar identidad. Es la opción más alineada con la normativa europea (DSA, directrices de protección de menores de la Comisión).
- **Estimación facial de edad** (Yoti, Didit u otros) con borrado inmediato de la imagen, con caída a documento si la estimación es dudosa.
- **Verificación documental** (Veriff, Onfido, Didit…), como último recurso.

Para añadir uno: implementar un nuevo `case` en `backend/src/routes/age.ts` que cree la sesión del proveedor, y un endpoint de *webhook* firmado que marque `users.age_verified_at`. La app ya muestra el estado (pendiente, aprobado, rechazado, no configurado).

## Otras protecciones en RETRO

- Moderadores por sala, silenciar, expulsión temporal, bloqueo personal y denuncias con copia del mensaje.
- Motivo de denuncia específico «posible menor de edad».
- Antiflood (5 mensajes / 5 s) y límite de 500 caracteres.
- Retención limitada de mensajes (7 días por defecto).

> Esto es un diseño técnico, no asesoramiento legal. Antes del lanzamiento público conviene revisarlo con un abogado especializado en DSA/RGPD.
