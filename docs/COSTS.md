# Presupuesto mensual estimado

Precios consultados el 19/12/2026, sin IVA. Los precios de la nube cambian a menudo (Hetzner subió sus planes dos veces en 2026 y Cloudflare sube R2 en 2027), así que revísalos antes de contratar.

## Fase 1 (lo que existe hoy)

| Concepto | Opción | Coste/mes |
|---|---|---|
| Servidor (API + PostgreSQL en el mismo VPS) | Hetzner CX23 (2 vCPU, 4 GB) si hay disponibilidad, o CPX22 | ≈ €6 – €20 |
| Copias de seguridad externas | Cloudflare R2 (10 GB gratis) | €0 – €1 |
| Dominio | .com / .app | ≈ €1 – €2 (prorrateado) |
| HTTPS | Let's Encrypt vía Caddy | €0 |
| CI y APK | GitHub Actions en repo privado (minutos gratuitos del plan) | €0 |
| **Total** | | **≈ €7 – €25/mes** |

Capacidad aproximada: varios miles de usuarios registrados y cientos de conexiones simultáneas.

## Fase 2–3 (multimedia, llamadas, directos), escenario 10.000 usuarios activos/mes

| Concepto | Referencia de precio | Estimación |
|---|---|---|
| Servidores (2 instancias + BD dedicada) | Hetzner CPX32 ≈ €35,99/mes cada una | ≈ €70 – €110 |
| Almacenamiento multimedia | R2: $0,0185/GB-mes (2027), **salida gratuita**, 10 GB gratis | 1 TB ≈ $19 |
| Llamadas/videollamadas | LiveKit Cloud: Build gratis (5.000 min participante), Ship desde $50 (150.000 min, 250 GB), excedente $0,0005/min | $0 – $150 |
| Push | FCM | €0 |
| TURN para llamadas 1 a 1 | coturn en un VPS pequeño (el tráfico relayado suele ser una minoría de llamadas) | ≈ €5 – €20 |
| Traducción | DeepL API Free: 500.000 caracteres/mes gratis; por encima, DeepL Pro (cuota fija + por carácter, ver tarifa vigente) o LibreTranslate autoalojado | €0 – variable |
| Verificación de edad | Por verificación; precio según contrato (los proveedores no publican tarifa fija para la UE) | Variable: presupuestar por usuario de RETRO |
| **Total orientativo** | | **≈ €150 – €400/mes** + verificaciones |

## Fase 4 (IA)

El coste depende del uso: se factura por tokens (texto) o por minuto (voz). Estrategia de control:
- Límites por usuario y por plan, configurables en el servidor.
- Modelos pequeños para tareas simples (traducción, resúmenes cortos) y modelos grandes solo cuando el usuario lo pide.
- Caché de traducciones y resúmenes.

## Lo que no conviene construir desde cero

Llamadas/directos (LiveKit), almacenamiento (R2/S3), push (FCM) y pagos (Stripe/tiendas): se integran como proveedores. Así el arranque cuesta decenas de euros al mes y no miles.

Fuentes: [DeepL API Free](https://support.deepl.com/hc/en-us/articles/360021200939-DeepL-API-Free), [Cloudflare R2 pricing](https://developers.cloudflare.com/r2/pricing/), [LiveKit pricing](https://livekit.com/pricing), [Hetzner Cloud 2026 (bitdoze)](https://www.bitdoze.com/hetzner-cloud-cost-optimized-plans/).
