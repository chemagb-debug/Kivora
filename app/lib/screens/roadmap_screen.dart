import 'package:material_ui/material_ui.dart';
import '../core/theme.dart';
import '../ui/widgets.dart';

enum RoadmapSection { all, ai, vault }

class _Item {
  final String name;
  final String status; // hecho | fase N | proveedor
  const _Item(this.name, this.status);
}

class _Group {
  final String title;
  final IconData icon;
  final Gradient gradient;
  final String? note;
  final List<_Item> items;
  const _Group(this.title, this.icon, this.gradient, this.items, {this.note});
}

const _groups = <RoadmapSection, _Group>{
  RoadmapSection.ai: _Group('KIVORA AI', Icons.auto_awesome, K.aiGrad, [
    _Item('Asistente personal y conversación por voz', 'Fase 4'),
    _Item('Redacción, respuestas inteligentes y traducción', 'Fase 4'),
    _Item('Resumen de conversaciones (solo las que autorices)', 'Fase 4'),
    _Item('Transcripción de audio y subtítulos', 'Fase 4'),
    _Item('Generación de imágenes, vídeo y avatares', 'Requiere proveedor'),
    _Item('Moderación configurable y clips automáticos', 'Fase 4'),
  ], note: 'La IA todavía NO está conectada en esta versión. Se integrará con proveedores intercambiables (p. ej. Anthropic Claude, OpenAI, Google, modelos abiertos) mediante una capa común. '
      'Nunca leerá tus conversaciones privadas sin tu autorización explícita.'),
  RoadmapSection.vault: _Group('KIVORA VAULT', Icons.inventory_2_outlined, K.vaultGrad, [
    _Item('Fotos, vídeos, documentos y notas', 'Fase 5'),
    _Item('Carpetas, búsqueda y sincronización', 'Fase 5'),
    _Item('Copias de seguridad', 'Fase 5'),
  ], note: 'Requiere almacenamiento de objetos (S3, Cloudflare R2 o similar). Aún no disponible.'),
};

const _all = <_Group>[
  _Group('Fase 1 · Base', Icons.check_circle_outline, K.privateGrad, [
    _Item('Registro, inicio de sesión y perfil', 'Hecho'),
    _Item('Dispositivos vinculados (ver y cerrar sesiones)', 'Hecho'),
    _Item('Exportar y borrar tu cuenta', 'Hecho'),
    _Item('Contactos por ID de KIVORA (sin teléfono)', 'Hecho'),
    _Item('Chats individuales en tiempo real', 'Hecho'),
    _Item('Grupos con administradores', 'Hecho'),
    _Item('Responder, editar y borrar mensajes', 'Hecho'),
    _Item('Bloqueo de usuarios', 'Hecho'),
    _Item('Perfiles públicos, seguir y descubrir', 'Hecho'),
    _Item('RETRO: nicks, 18 salas oficiales, crear salas', 'Hecho'),
    _Item('RETRO: moderación, silenciar, expulsar, denunciar', 'Hecho'),
    _Item('RETRO: verificación de edad (modo admin; proveedor externo pendiente)', 'Hecho'),
  ]),
  _Group('Fase 2 · Comunicación avanzada', Icons.call_outlined, K.privateGrad, [
    _Item('Notas de voz, fotos, vídeos y archivos', 'Hecho'),
    _Item('Llamadas y videollamadas 1 a 1 (WebRTC)', 'Hecho'),
    _Item('Notificaciones con la app en segundo plano', 'Hecho'),
    _Item('Notificaciones push con la app cerrada (requiere proyecto Firebase)', 'Preparado'),
    _Item('Traducción bajo demanda (requiere DeepL o LibreTranslate)', 'Preparado'),
    _Item('Llamadas de grupo (LiveKit)', 'Pendiente'),
    _Item('Cifrado de extremo a extremo (protocolo Signal)', 'Pendiente'),
  ]),
  _Group('Fase 3 · Red social', Icons.public, K.worldGrad, [
    _Item('Shorts, canales y comunidades', 'Fase 3'),
    _Item('KIVORA LIVE: directos', 'Fase 3'),
    _Item('Suscripciones', 'Fase 3'),
  ]),
  _Group('Fase 4 · Inteligencia artificial', Icons.auto_awesome, K.aiGrad, [
    _Item('Asistente, voz, memoria, resúmenes', 'Fase 4'),
  ]),
  _Group('Fase 5 · Monetización y ecosistema', Icons.storefront_outlined, K.vaultGrad, [
    _Item('Pagos, regalos, Vault, miniaplicaciones', 'Fase 5'),
  ]),
];

class RoadmapScreen extends StatelessWidget {
  final RoadmapSection section;
  const RoadmapScreen({super.key, required this.section});

  @override
  Widget build(BuildContext context) {
    final groups = section == RoadmapSection.all ? _all : [_groups[section]!];
    return Scaffold(
      appBar: AppBar(title: Text(section == RoadmapSection.all ? 'Hoja de ruta' : groups.first.title)),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        for (final g in groups) ...[
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(gradient: g.gradient, borderRadius: BorderRadius.circular(20)),
            child: Row(children: [
              Icon(g.icon, color: Colors.white),
              const SizedBox(width: 12),
              Expanded(child: Text(g.title, style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800))),
            ]),
          ),
          if (g.note != null) ...[
            const SizedBox(height: 12),
            Glass(child: Text(g.note!, style: const TextStyle(color: K.textDim, height: 1.45))),
          ],
          const SizedBox(height: 8),
          for (final i in g.items)
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 4),
              leading: Icon(i.status.startsWith('Hecho') ? Icons.check_circle : Icons.schedule, color: i.status.startsWith('Hecho') ? K.turquoise : K.textDim),
              title: Text(i.name),
              trailing: Pill(i.status, color: i.status.startsWith('Hecho') ? K.turquoise : (i.status.startsWith('Requiere') ? Colors.orange : K.purple)),
            ),
          const SizedBox(height: 20),
        ],
      ]),
    );
  }
}
