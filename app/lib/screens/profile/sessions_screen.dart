import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../../core/models.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../ui/widgets.dart';

class SessionsScreen extends StatefulWidget {
  const SessionsScreen({super.key});
  @override
  State<SessionsScreen> createState() => _SessionsScreenState();
}

class _SessionsScreenState extends State<SessionsScreen> {
  List<dynamic>? _sessions;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await context.read<Session>().api.get('/v1/me/sessions');
      if (mounted) setState(() => _sessions = r['sessions']);
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _revoke(String id) async {
    try {
      await context.read<Session>().api.delete('/v1/me/sessions/$id');
      _load();
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Dispositivos vinculados')),
      body: _sessions == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.all(16), children: [
              const Text('Estas son las sesiones abiertas con tu cuenta. Si no reconoces alguna, ciérrala.', style: TextStyle(color: K.textDim)),
              const SizedBox(height: 12),
              for (final s in _sessions!)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Glass(
                    child: Row(children: [
                      Icon(s['current'] == true ? Icons.smartphone : Icons.devices_other, color: s['current'] == true ? K.turquoise : K.text),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('${s['deviceName']}${s['current'] == true ? ' (este dispositivo)' : ''}', style: const TextStyle(fontWeight: FontWeight.w600)),
                          Text('Último uso: ${timeLabel(parseDate(s['lastUsedAt']) ?? DateTime.now())} · desde ${timeLabel(parseDate(s['createdAt']) ?? DateTime.now())}', style: const TextStyle(color: K.textDim, fontSize: 12)),
                        ]),
                      ),
                      if (s['current'] != true) TextButton(onPressed: () => _revoke(s['id']), child: const Text('Cerrar', style: TextStyle(color: K.danger))),
                    ]),
                  ),
                ),
            ]),
    );
  }
}
