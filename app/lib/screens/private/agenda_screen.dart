import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phone_numbers_parser/phone_numbers_parser.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/models.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../ui/widgets.dart';
import '../phone_verify_screen.dart';

/// Convierte un número de la agenda a formato internacional (E.164). Devuelve null si no es válido.
String? toE164(String raw, String region) {
  try {
    final iso = IsoCode.values.firstWhere((c) => c.name == region.toUpperCase(), orElse: () => IsoCode.ES);
    final p = PhoneNumber.parse(raw, callerCountry: iso);
    if (!p.isValid()) return null;
    return p.international;
  } catch (_) {
    return null;
  }
}

class _AgendaEntry {
  final String name, phone;
  PublicUser? user;
  bool isContact = false;
  _AgendaEntry(this.name, this.phone);
}

/// Contactos de la agenda: quién usa KIVORA (para añadirlo) y a quién invitar.
class AgendaScreen extends StatefulWidget {
  const AgendaScreen({super.key});
  @override
  State<AgendaScreen> createState() => _AgendaScreenState();
}

class _AgendaScreenState extends State<AgendaScreen> {
  List<_AgendaEntry>? _entries;
  bool _loading = false;
  String? _error;
  String _filter = '';

  Session get _s => context.read<Session>();

  Future<void> _scan() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Buscar en tu agenda'),
        content: const Text(
          'KIVORA enviará los números de tu agenda, cifrados en tránsito, solo para comprobar cuáles usan KIVORA. '
          'No se guardan en el servidor ni se usan para nada más. Los nombres de tus contactos no salen de tu móvil.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Ahora no')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Permitir')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() { _loading = true; _error = null; });
    try {
      final status = await FlutterContacts.permissions.request(PermissionType.read);
      if (status != PermissionStatus.granted && status != PermissionStatus.limited) {
        setState(() { _loading = false; _error = 'Sin permiso para leer la agenda. Puedes darlo en los ajustes de Android.'; });
        return;
      }
      final contacts = await FlutterContacts.getAll(properties: {ContactProperty.name, ContactProperty.phone});
      final region = _s.phoneRegion;
      final byPhone = <String, _AgendaEntry>{};
      for (final c in contacts) {
        final name = (c.displayName ?? '').trim();
        for (final ph in c.phones) {
          final e164 = toE164(ph.number, region);
          if (e164 != null && e164 != _s.me?.phone) byPhone.putIfAbsent(e164, () => _AgendaEntry(name.isEmpty ? e164 : name, e164));
        }
      }
      final phones = byPhone.keys.toList();
      for (var i = 0; i < phones.length; i += 3000) {
        final chunk = phones.sublist(i, i + 3000 > phones.length ? phones.length : i + 3000);
        final r = await _s.api.post('/v1/contacts/discover', {'phones': chunk});
        for (final m in (r['matches'] as List)) {
          final e = byPhone[m['phone']];
          if (e != null) {
            e.user = PublicUser.fromJson(Map<String, dynamic>.from(m['user']));
            e.isContact = m['isContact'] == true;
          }
        }
      }
      final list = byPhone.values.toList()
        ..sort((a, b) {
          if ((a.user != null) != (b.user != null)) return a.user != null ? -1 : 1;
          return a.name.toLowerCase().compareTo(b.name.toLowerCase());
        });
      if (mounted) setState(() { _entries = list; _loading = false; });
    } catch (e) {
      if (mounted) setState(() { _loading = false; _error = e.toString(); });
    }
  }

  Future<void> _add(_AgendaEntry e) async {
    try {
      await _s.api.post('/v1/contacts', {'kivoraId': e.user!.kivoraId, 'alias': e.name});
      setState(() => e.isContact = true);
      if (mounted) showInfo(context, '${e.name} añadido a tus contactos');
    } catch (err) {
      if (mounted) showError(context, err);
    }
  }

  Future<void> _invite(_AgendaEntry e) async {
    final me = _s.me!;
    final base = _s.serverUrl.endsWith('/') ? _s.serverUrl.substring(0, _s.serverUrl.length - 1) : _s.serverUrl;
    final text = 'Te invito a KIVORA 👋 Mi ID es @${me.kivoraId}. Instala la app y añádeme: $base/i/${me.kivoraId}';
    final sms = Uri(scheme: 'sms', path: e.phone, queryParameters: {'body': text});
    if (!await launchUrl(sms)) await shareInvite(_s.serverUrl, me.kivoraId);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<Session>();
    final entries = _entries?.where((e) => _filter.isEmpty || e.name.toLowerCase().contains(_filter) || e.phone.contains(_filter)).toList();
    final onKivora = entries?.where((e) => e.user != null).toList() ?? [];
    final others = entries?.where((e) => e.user == null).toList() ?? [];
    return Scaffold(
      appBar: AppBar(title: const Text('Tu agenda')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _entries == null
              ? EmptyState(
                  icon: Icons.contacts_outlined,
                  title: 'Encuentra a tus amigos',
                  subtitle: _error ??
                      (s.me?.phoneVerified == true
                          ? 'Mira quién de tu agenda ya usa KIVORA e invita al resto.'
                          : 'Mira quién de tu agenda ya usa KIVORA. Verifica tu número para que ellos también te encuentren.'),
                  action: Column(mainAxisSize: MainAxisSize.min, children: [
                    FilledButton.icon(onPressed: _scan, icon: const Icon(Icons.search), label: const Text('Buscar en mi agenda')),
                    if (s.me?.phoneVerified != true && s.phoneProvider != 'none') ...[
                      const SizedBox(height: 8),
                      OutlinedButton(
                        onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PhoneVerifyScreen(optional: true))),
                        child: const Text('Verificar mi número'),
                      ),
                    ],
                  ]),
                )
              : ListView(children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                    child: TextField(
                      onChanged: (v) => setState(() => _filter = v.toLowerCase()),
                      decoration: const InputDecoration(hintText: 'Buscar', prefixIcon: Icon(Icons.search), isDense: true),
                    ),
                  ),
                  _header('En KIVORA (${onKivora.length})'),
                  if (onKivora.isEmpty)
                    const Padding(padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8), child: Text('Ninguno de tus contactos usa KIVORA todavía. ¡Invítalos!', style: TextStyle(color: K.textDim))),
                  for (final e in onKivora)
                    ListTile(
                      leading: KAvatar(name: e.user!.displayName, color: e.user!.avatarColor),
                      title: Text(e.name),
                      subtitle: Text('@${e.user!.kivoraId}', style: const TextStyle(color: K.textDim)),
                      trailing: e.isContact
                          ? const Icon(Icons.check_circle, color: K.turquoise)
                          : FilledButton(onPressed: () => _add(e), child: const Text('Añadir')),
                    ),
                  _header('Invitar a KIVORA (${others.length})'),
                  for (final e in others)
                    ListTile(
                      leading: KAvatar(name: e.name, color: '#3F3F55'),
                      title: Text(e.name),
                      subtitle: Text(e.phone, style: const TextStyle(color: K.textDim)),
                      trailing: TextButton(onPressed: () => _invite(e), child: const Text('Invitar')),
                    ),
                  const SizedBox(height: 24),
                ]),
    );
  }

  Widget _header(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
        child: Text(t, style: const TextStyle(color: K.turquoise, fontWeight: FontWeight.w700)),
      );
}
