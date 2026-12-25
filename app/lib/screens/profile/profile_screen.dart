import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../ui/widgets.dart';
import '../server_settings.dart';
import '../roadmap_screen.dart';
import '../world/profile_view.dart';
import 'sessions_screen.dart';
import 'admin_screen.dart';
import '../phone_verify_screen.dart';

const _palette = ['#8B5CF6', '#3B82F6', '#14B8A6', '#EC4899', '#F59E0B', '#06B6D4', '#A855F7', '#EF4444', '#22C55E', '#64748B'];

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  Future<void> _edit(BuildContext context) async {
    final s = context.read<Session>();
    final me = s.me!;
    final name = TextEditingController(text: me.displayName);
    final bio = TextEditingController(text: me.bio);
    String color = me.avatarColor;
    bool isPublic = me.isPublic;
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => Padding(
          padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.of(ctx).viewInsets.bottom),
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Editar perfil', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
              const SizedBox(height: 16),
              Center(child: KAvatar(name: name.text, color: color, size: 80)),
              const SizedBox(height: 16),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final c in _palette)
                  GestureDetector(
                    onTap: () => setS(() => color = c),
                    child: Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(color: Color(int.parse('FF${c.substring(1)}', radix: 16)), shape: BoxShape.circle, border: Border.all(color: color == c ? Colors.white : Colors.transparent, width: 3)),
                    ),
                  ),
              ]),
              const SizedBox(height: 16),
              TextField(controller: name, maxLength: 60, onChanged: (_) => setS(() {}), decoration: const InputDecoration(labelText: 'Nombre visible')),
              TextField(controller: bio, maxLength: 280, maxLines: 3, decoration: const InputDecoration(labelText: 'Biografía')),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: isPublic,
                onChanged: (v) => setS(() => isPublic = v),
                title: const Text('Perfil público en WORLD'),
                subtitle: const Text('Si lo desactivas, solo te verán tus contactos.', style: TextStyle(color: K.textDim)),
              ),
              const SizedBox(height: 12),
              GradientButton(label: 'Guardar', onPressed: () => Navigator.pop(ctx, true)),
            ]),
          ),
        ),
      ),
    );
    if (ok != true) return;
    try {
      await s.updateProfile({'displayName': name.text.trim(), 'bio': bio.text.trim(), 'avatarColor': color, 'isPublic': isPublic});
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  Future<void> _export(BuildContext context) async {
    try {
      final data = await context.read<Session>().api.get('/v1/me/export');
      final pretty = const JsonEncoder.withIndent('  ').convert(data);
      if (!context.mounted) return;
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Tus datos'),
          content: SizedBox(width: double.maxFinite, height: 360, child: SingleChildScrollView(child: SelectableText(pretty, style: const TextStyle(fontFamily: 'monospace', fontSize: 11)))),
          actions: [
            TextButton(onPressed: () { Clipboard.setData(ClipboardData(text: pretty)); showInfo(context, 'Copiado al portapapeles'); }, child: const Text('Copiar')),
            FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cerrar')),
          ],
        ),
      );
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  Future<void> _delete(BuildContext context) async {
    final pass = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Eliminar cuenta'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Se borrarán tu perfil, contactos, mensajes y seguidores. No se puede deshacer.'),
          const SizedBox(height: 16),
          TextField(controller: pass, obscureText: true, decoration: const InputDecoration(labelText: 'Confirma tu contraseña')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(style: FilledButton.styleFrom(backgroundColor: K.danger), onPressed: () => Navigator.pop(ctx, true), child: const Text('Eliminar')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    try {
      await context.read<Session>().deleteAccount(pass.text);
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<Session>();
    final me = s.me;
    if (me == null) return const SizedBox();
    return AuroraBackground(
      colors: const [K.violet, K.purple, K.neonBlue],
      child: SafeArea(
        bottom: false,
        child: ListView(padding: const EdgeInsets.fromLTRB(20, 16, 20, 24), children: [
          Row(children: [
            const Text('Perfil', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800)),
            const Spacer(),
            IconButton(icon: const Icon(Icons.edit_outlined), onPressed: () => _edit(context)),
          ]),
          const SizedBox(height: 16),
          Glass(
            child: Row(children: [
              KAvatar(name: me.displayName, color: me.avatarColor, size: 68),
              const SizedBox(width: 16),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(me.displayName, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                  Text('@${me.kivoraId}', style: const TextStyle(color: K.textDim)),
                  const SizedBox(height: 6),
                  Wrap(spacing: 6, runSpacing: 4, children: [
                    Pill(me.isPublic ? 'Perfil público' : 'Perfil privado', color: me.isPublic ? K.pink : K.textDim),
                    if (me.ageVerified) const Pill('+18 verificado', color: K.turquoise),
                    if (me.isAdmin) const Pill('Admin', color: Colors.orange),
                  ]),
                ]),
              ),
            ]),
          ),
          if (me.bio.isNotEmpty) Padding(padding: const EdgeInsets.fromLTRB(4, 12, 4, 0), child: Text(me.bio, style: const TextStyle(color: K.textDim))),
          const SizedBox(height: 20),
          _tile(context, Icons.public, 'Ver mi perfil público', () => Navigator.push(context, MaterialPageRoute(builder: (_) => ProfileView(kivoraId: me.kivoraId)))),
          _tile(
            context,
            Icons.phone_android,
            'Número de teléfono',
            () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PhoneVerifyScreen(optional: true))),
            subtitle: me.phoneVerified ? '${me.phone} · verificado' : (s.phoneProvider == 'none' ? 'Verificación aún no activada en el servidor' : 'Sin verificar'),
          ),
          if (me.phoneVerified)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Glass(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                radius: 16,
                child: SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: me.phoneDiscoverable,
                  onChanged: (v) => s.updateProfile({'phoneDiscoverable': v}).catchError((e) { if (context.mounted) showError(context, e); }),
                  title: const Text('Que me encuentren por mi número', style: TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: const Text('Quien tenga tu número en su agenda verá que usas KIVORA.', style: TextStyle(color: K.textDim, fontSize: 12)),
                ),
              ),
            ),
          _tile(context, Icons.share_outlined, 'Invitar amigos', () => shareInvite(s.serverUrl, me.kivoraId), subtitle: 'Envía tu ID @${me.kivoraId} por WhatsApp o SMS'),
          _tile(context, Icons.translate, 'Idioma de traducción', () => _language(context), subtitle: _langs[me.preferredLanguage] ?? me.preferredLanguage),
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Glass(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              radius: 16,
              child: SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: me.notifyPreviews,
                onChanged: (v) => s.updateProfile({'notifyPreviews': v}).catchError((e) { if (context.mounted) showError(context, e); }),
                title: const Text('Mostrar el texto en las notificaciones', style: TextStyle(fontWeight: FontWeight.w600)),
                subtitle: const Text('Si está apagado, solo verás quién te escribe.', style: TextStyle(color: K.textDim, fontSize: 12)),
              ),
            ),
          ),
          _tile(context, Icons.devices_outlined, 'Dispositivos vinculados', () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SessionsScreen()))),
          _tile(context, Icons.download_outlined, 'Exportar mis datos', () => _export(context)),
          _tile(context, Icons.rocket_launch_outlined, 'Hoja de ruta', () => Navigator.push(context, MaterialPageRoute(builder: (_) => const RoadmapScreen(section: RoadmapSection.all)))),
          _tile(context, Icons.dns_outlined, 'Servidor', () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ServerSettingsScreen())), subtitle: s.serverUrl),
          if (me.isAdmin) _tile(context, Icons.admin_panel_settings_outlined, 'Panel de moderación', () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AdminScreen()))),
          const SizedBox(height: 12),
          const Glass(
            child: Text(
              'Privacidad: nunca mostramos tu email, teléfono ni fecha de nacimiento. No hay publicidad basada en tus conversaciones.',
              style: TextStyle(color: K.textDim, fontSize: 13),
            ),
          ),
          const SizedBox(height: 12),
          _tile(context, Icons.logout, 'Cerrar sesión', () => s.logout()),
          _tile(context, Icons.delete_forever_outlined, 'Eliminar cuenta', () => _delete(context), danger: true),
          const SizedBox(height: 16),
          const Center(child: Text('KIVORA 0.2.1 · Fase 2', style: TextStyle(color: K.textDim, fontSize: 12))),
        ]),
      ),
    );
  }

  static const _langs = {
    'es': 'Español', 'en': 'English', 'fr': 'Français', 'de': 'Deutsch', 'it': 'Italiano', 'pt': 'Português', 'ca': 'Català',
    'nl': 'Nederlands', 'pl': 'Polski', 'ro': 'Română', 'ar': 'العربية', 'zh': '中文', 'ja': '日本語', 'ko': '한국어', 'ru': 'Русский', 'uk': 'Українська', 'tr': 'Türkçe',
  };

  void _language(BuildContext context) {
    final s = context.read<Session>();
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.7),
          child: ListView(shrinkWrap: true, children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                s.feature('translation')
                    ? 'Los mensajes que elijas traducir se mostrarán en este idioma.'
                    : 'Este servidor aún no tiene un servicio de traducción configurado.',
                style: const TextStyle(color: K.textDim),
              ),
            ),
            for (final e in _langs.entries)
              ListTile(
                title: Text(e.value),
                trailing: s.me?.preferredLanguage == e.key ? const Icon(Icons.check, color: K.turquoise) : null,
                onTap: () {
                  Navigator.pop(ctx);
                  s.updateProfile({'preferredLanguage': e.key}).catchError((err) { if (context.mounted) showError(context, err); });
                },
              ),
          ]),
        ),
      ),
    );
  }

  Widget _tile(BuildContext context, IconData icon, String title, VoidCallback onTap, {String? subtitle, bool danger = false}) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Glass(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          radius: 16,
          onTap: onTap,
          child: Row(children: [
            Icon(icon, color: danger ? K.danger : K.text),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: TextStyle(fontWeight: FontWeight.w600, color: danger ? K.danger : K.text)),
                if (subtitle != null) Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: K.textDim, fontSize: 12)),
              ]),
            ),
            const Icon(Icons.chevron_right, color: K.textDim),
          ]),
        ),
      );
}
