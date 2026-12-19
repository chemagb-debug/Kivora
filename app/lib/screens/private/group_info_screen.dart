import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../../core/models.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../ui/widgets.dart';
import '../world/profile_view.dart';

class GroupInfoScreen extends StatefulWidget {
  final Conversation conversation;
  const GroupInfoScreen({super.key, required this.conversation});
  @override
  State<GroupInfoScreen> createState() => _GroupInfoScreenState();
}

class _GroupInfoScreenState extends State<GroupInfoScreen> {
  late Conversation _c = widget.conversation;
  Session get _s => context.read<Session>();

  Future<void> _reload() async {
    try {
      final r = await _s.api.get('/v1/conversations/${_c.id}');
      if (mounted) setState(() => _c = Conversation.fromJson(r['conversation']));
    } catch (_) {}
  }

  Future<void> _edit() async {
    final title = TextEditingController(text: _c.title);
    final desc = TextEditingController(text: _c.description);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Editar grupo'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: title, decoration: const InputDecoration(labelText: 'Nombre')),
          const SizedBox(height: 12),
          TextField(controller: desc, maxLines: 3, decoration: const InputDecoration(labelText: 'Descripción')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Guardar')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _s.api.patch('/v1/conversations/${_c.id}', {'title': title.text.trim(), 'description': desc.text.trim()});
      _reload();
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _addMembers() async {
    try {
      final r = await _s.api.get('/v1/contacts');
      final contacts = (r['contacts'] as List).map((e) => PublicUser.fromJson(e)).where((u) => !_c.members.any((m) => m.id == u.id)).toList();
      if (!mounted) return;
      if (contacts.isEmpty) return showInfo(context, 'Todos tus contactos ya están en el grupo');
      final selected = <String>{};
      final ok = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setS) => SafeArea(
            child: SizedBox(
              height: MediaQuery.of(ctx).size.height * 0.6,
              child: Column(children: [
                const Text('Añadir miembros', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                Expanded(
                  child: ListView(children: [
                    for (final u in contacts)
                      CheckboxListTile(
                        value: selected.contains(u.id),
                        onChanged: (v) => setS(() => v == true ? selected.add(u.id) : selected.remove(u.id)),
                        secondary: KAvatar(name: u.shownName, color: u.avatarColor, size: 36),
                        title: Text(u.shownName),
                      ),
                  ]),
                ),
                Padding(padding: const EdgeInsets.all(16), child: GradientButton(label: 'Añadir', gradient: K.privateGrad, onPressed: () => Navigator.pop(ctx, true))),
              ]),
            ),
          ),
        ),
      );
      if (ok == true && selected.isNotEmpty) {
        await _s.api.post('/v1/conversations/${_c.id}/members', {'userIds': selected.toList()});
        _reload();
      }
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _memberAction(PublicUser m, String action) async {
    try {
      switch (action) {
        case 'profile':
          Navigator.push(context, MaterialPageRoute(builder: (_) => ProfileView(kivoraId: m.kivoraId)));
          return;
        case 'admin':
        case 'member':
          await _s.api.put('/v1/conversations/${_c.id}/members/${m.id}/role', {'role': action});
          break;
        case 'remove':
          await _s.api.delete('/v1/conversations/${_c.id}/members/${m.id}');
          break;
      }
      _reload();
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _leave() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Salir del grupo?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(style: FilledButton.styleFrom(backgroundColor: K.danger), onPressed: () => Navigator.pop(ctx, true), child: const Text('Salir')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _s.api.delete('/v1/conversations/${_c.id}/members/${_s.me!.id}');
      if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final myId = _s.me!.id;
    const roleLabel = {'owner': 'Propietario', 'admin': 'Admin', 'member': ''};
    return Scaffold(
      appBar: AppBar(title: const Text('Info del grupo'), actions: [
        if (_c.isAdmin) IconButton(icon: const Icon(Icons.edit_outlined), onPressed: _edit),
      ]),
      body: ListView(children: [
        const SizedBox(height: 12),
        Center(child: KAvatar(name: _c.title ?? 'Grupo', color: '#14B8A6', size: 88, icon: Icons.groups)),
        const SizedBox(height: 12),
        Center(child: Text(_c.title ?? 'Grupo', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800))),
        if (_c.description.isNotEmpty)
          Padding(padding: const EdgeInsets.fromLTRB(24, 8, 24, 0), child: Text(_c.description, textAlign: TextAlign.center, style: const TextStyle(color: K.textDim))),
        const SizedBox(height: 20),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(children: [
            Text('${_c.members.length} miembros', style: const TextStyle(fontWeight: FontWeight.w700)),
            const Spacer(),
            if (_c.isAdmin) TextButton.icon(onPressed: _addMembers, icon: const Icon(Icons.person_add_alt), label: const Text('Añadir')),
          ]),
        ),
        for (final m in _c.members)
          ListTile(
            leading: KAvatar(name: m.displayName, color: m.avatarColor, size: 40),
            title: Text(m.id == myId ? '${m.displayName} (tú)' : m.displayName),
            subtitle: Text('@${m.kivoraId}', style: const TextStyle(color: K.textDim)),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              if ((roleLabel[m.role] ?? '').isNotEmpty) Pill(roleLabel[m.role]!, color: K.turquoise),
              if (m.id != myId)
                PopupMenuButton<String>(
                  onSelected: (v) => _memberAction(m, v),
                  itemBuilder: (_) => [
                    const PopupMenuItem(value: 'profile', child: Text('Ver perfil')),
                    if (_c.myRole == 'owner' && m.role == 'member') const PopupMenuItem(value: 'admin', child: Text('Hacer admin')),
                    if (_c.myRole == 'owner' && m.role == 'admin') const PopupMenuItem(value: 'member', child: Text('Quitar admin')),
                    if (_c.isAdmin && m.role != 'owner') const PopupMenuItem(value: 'remove', child: Text('Quitar del grupo')),
                  ],
                ),
            ]),
          ),
        const SizedBox(height: 16),
        ListTile(leading: const Icon(Icons.logout, color: K.danger), title: const Text('Salir del grupo', style: TextStyle(color: K.danger)), onTap: _leave),
        const SizedBox(height: 24),
      ]),
    );
  }
}
