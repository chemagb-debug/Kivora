import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../ui/widgets.dart';

/// Panel mínimo de moderación: verificaciones de edad pendientes y denuncias.
class AdminScreen extends StatefulWidget {
  const AdminScreen({super.key});
  @override
  State<AdminScreen> createState() => _AdminScreenState();
}

class _AdminScreenState extends State<AdminScreen> {
  List<dynamic>? _age, _reports;
  Session get _s => context.read<Session>();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final a = await _s.api.get('/v1/admin/age-verification');
      final r = await _s.api.get('/v1/admin/reports');
      if (mounted) setState(() { _age = a['requests']; _reports = r['reports']; });
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _decide(String id, bool approve) async {
    try {
      await _s.api.post('/v1/admin/age-verification/$id/decide', {'approve': approve});
      _load();
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _close(dynamic id) async {
    try {
      await _s.api.patch('/v1/admin/reports/$id', {'status': 'closed'});
      _load();
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Moderación'),
          bottom: TabBar(tabs: [Tab(text: 'Edad (${_age?.length ?? 0})'), Tab(text: 'Denuncias (${_reports?.length ?? 0})')]),
        ),
        body: TabBarView(children: [
          _age == null
              ? const Center(child: CircularProgressIndicator())
              : _age!.isEmpty
                  ? const EmptyState(icon: Icons.verified_user_outlined, title: 'No hay solicitudes pendientes')
                  : ListView(children: [
                      for (final r in _age!)
                        ListTile(
                          title: Text('${r['displayName']} (@${r['kivoraId']})'),
                          subtitle: Text('Edad declarada: ${r['declaredAge']}', style: const TextStyle(color: K.textDim)),
                          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                            IconButton(icon: const Icon(Icons.close, color: K.danger), onPressed: () => _decide(r['id'], false)),
                            IconButton(icon: const Icon(Icons.check, color: K.turquoise), onPressed: () => _decide(r['id'], true)),
                          ]),
                        ),
                    ]),
          _reports == null
              ? const Center(child: CircularProgressIndicator())
              : _reports!.isEmpty
                  ? const EmptyState(icon: Icons.flag_outlined, title: 'No hay denuncias abiertas')
                  : ListView(children: [
                      for (final r in _reports!)
                        ListTile(
                          title: Text('${r['reason']} · ${r['roomName'] ?? r['context']}'),
                          subtitle: Text('${r['messageSnapshot'] ?? ''}\nDenunciado: @${r['target'] ?? '?'} · por @${r['reporter'] ?? '?'}', style: const TextStyle(color: K.textDim)),
                          isThreeLine: true,
                          trailing: TextButton(onPressed: () => _close(r['id']), child: const Text('Cerrar')),
                        ),
                    ]),
        ]),
      ),
    );
  }
}
