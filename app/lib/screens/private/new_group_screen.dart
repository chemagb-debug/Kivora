import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../../core/models.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../ui/widgets.dart';

class NewGroupScreen extends StatefulWidget {
  final List<PublicUser> contacts;
  const NewGroupScreen({super.key, required this.contacts});
  @override
  State<NewGroupScreen> createState() => _NewGroupScreenState();
}

class _NewGroupScreenState extends State<NewGroupScreen> {
  final _title = TextEditingController();
  final _desc = TextEditingController();
  final Set<String> _selected = {};
  bool _busy = false;

  Future<void> _create() async {
    if (_title.text.trim().isEmpty) return showInfo(context, 'Ponle un nombre al grupo');
    setState(() => _busy = true);
    try {
      final r = await context.read<Session>().api.post('/v1/conversations/group', {
        'title': _title.text.trim(),
        'description': _desc.text.trim(),
        'memberIds': _selected.toList(),
      });
      if (mounted) Navigator.pop(context, Conversation.fromJson(r['conversation']));
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Nuevo grupo')),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(children: [
            TextField(controller: _title, maxLength: 80, decoration: const InputDecoration(labelText: 'Nombre del grupo', prefixIcon: Icon(Icons.groups_outlined))),
            TextField(controller: _desc, maxLength: 500, decoration: const InputDecoration(labelText: 'Descripción (opcional)')),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(children: [
            Text('Miembros (${_selected.length})', style: const TextStyle(fontWeight: FontWeight.w700)),
            const Spacer(),
            const Text('Solo tus contactos', style: TextStyle(color: K.textDim, fontSize: 12)),
          ]),
        ),
        Expanded(
          child: widget.contacts.isEmpty
              ? const EmptyState(icon: Icons.people_outline, title: 'No tienes contactos', subtitle: 'Puedes crear el grupo y añadir gente después.')
              : ListView(children: [
                  for (final u in widget.contacts)
                    CheckboxListTile(
                      value: _selected.contains(u.id),
                      onChanged: (v) => setState(() => v == true ? _selected.add(u.id) : _selected.remove(u.id)),
                      secondary: KAvatar(name: u.shownName, color: u.avatarColor, size: 40),
                      title: Text(u.shownName),
                      subtitle: Text('@${u.kivoraId}', style: const TextStyle(color: K.textDim)),
                    ),
                ]),
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: GradientButton(label: 'Crear grupo', gradient: K.privateGrad, loading: _busy, onPressed: _create),
          ),
        ),
      ]),
    );
  }
}
