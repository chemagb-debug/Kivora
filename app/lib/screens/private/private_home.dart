import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../../core/models.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../ui/widgets.dart';
import 'chat_screen.dart';
import 'new_group_screen.dart';
import 'agenda_screen.dart';
import '../world/profile_view.dart';

class PrivateHome extends StatefulWidget {
  const PrivateHome({super.key});
  @override
  State<PrivateHome> createState() => _PrivateHomeState();
}

class _PrivateHomeState extends State<PrivateHome> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 2, vsync: this);
  List<Conversation>? _convs;
  List<PublicUser>? _contacts;
  String _filter = '';
  StreamSubscription? _sub;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _load();
    final s = context.read<Session>();
    _sub = s.realtime.events.listen((e) {
      final t = e['type'];
      if (t == 'chat.message' || t == 'chat.conversation.updated' || t == 'chat.message.updated' || t == 'ready') {
        _debounce?.cancel();
        _debounce = Timer(const Duration(milliseconds: 300), _loadConvs);
      }
    });
    _tabs.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _sub?.cancel();
    _debounce?.cancel();
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    await Future.wait([_loadConvs(), _loadContacts()]);
  }

  Future<void> _loadConvs() async {
    try {
      final r = await context.read<Session>().api.get('/v1/conversations');
      if (mounted) setState(() => _convs = (r['conversations'] as List).map((e) => Conversation.fromJson(e)).toList());
    } catch (e) {
      if (mounted) {
        setState(() => _convs ??= []);
        showError(context, e);
      }
    }
  }

  Future<void> _loadContacts() async {
    try {
      final r = await context.read<Session>().api.get('/v1/contacts');
      if (mounted) setState(() => _contacts = (r['contacts'] as List).map((e) => PublicUser.fromJson(e)).toList());
    } catch (_) {
      if (mounted) setState(() => _contacts ??= []);
    }
  }

  Future<void> _openDirect(PublicUser u) async {
    try {
      final r = await context.read<Session>().api.post('/v1/conversations/direct', {'userId': u.id});
      final c = Conversation.fromJson(r['conversation']);
      if (!mounted) return;
      await Navigator.push(context, MaterialPageRoute(builder: (_) => ChatScreen(conversation: c)));
      _loadConvs();
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _addContact() async {
    final handle = TextEditingController();
    final alias = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Añadir contacto'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Busca por su ID de KIVORA. No necesitas su teléfono.', style: TextStyle(color: K.textDim)),
          const SizedBox(height: 16),
          TextField(controller: handle, autofocus: true, decoration: const InputDecoration(labelText: 'ID de KIVORA', prefixText: '@')),
          const SizedBox(height: 12),
          TextField(controller: alias, decoration: const InputDecoration(labelText: 'Alias (opcional)')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Añadir')),
        ],
      ),
    );
    if (ok != true || handle.text.trim().isEmpty || !mounted) return;
    try {
      await context.read<Session>().api.post('/v1/contacts', {'kivoraId': handle.text.trim(), if (alias.text.trim().isNotEmpty) 'alias': alias.text.trim()});
      await _loadContacts();
      if (mounted) showInfo(context, 'Contacto añadido');
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = context.watch<Session>().me!;
    return Scaffold(
      backgroundColor: K.black,
      appBar: AppBar(
        title: const Row(children: [
          Icon(Icons.lock_outline, color: K.turquoise, size: 20),
          SizedBox(width: 8),
          Text('Private'),
        ]),
        actions: [
          IconButton(
            tooltip: 'Tu agenda',
            icon: const Icon(Icons.contacts_outlined),
            onPressed: () async {
              await Navigator.push(context, MaterialPageRoute(builder: (_) => const AgendaScreen()));
              _loadContacts();
            },
          ),
          IconButton(
            tooltip: 'Invitar amigos',
            icon: const Icon(Icons.share_outlined),
            onPressed: () { final s = context.read<Session>(); shareInvite(s.serverUrl, s.me!.kivoraId); },
          ),
          IconButton(tooltip: 'Añadir contacto', icon: const Icon(Icons.person_add_alt), onPressed: _addContact),
          IconButton(
            tooltip: 'Nuevo grupo',
            icon: const Icon(Icons.group_add_outlined),
            onPressed: () async {
              final c = await Navigator.push<Conversation>(context, MaterialPageRoute(builder: (_) => NewGroupScreen(contacts: _contacts ?? [])));
              if (c != null && context.mounted) {
                _loadConvs();
                Navigator.push(context, MaterialPageRoute(builder: (_) => ChatScreen(conversation: c)));
              }
            },
          ),
        ],
        bottom: TabBar(
          controller: _tabs,
          indicatorColor: K.turquoise,
          labelColor: K.text,
          unselectedLabelColor: K.textDim,
          dividerColor: Colors.transparent,
          tabs: const [Tab(text: 'Chats'), Tab(text: 'Contactos')],
        ),
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: TextField(
            onChanged: (v) => setState(() => _filter = v.toLowerCase()),
            decoration: const InputDecoration(hintText: 'Buscar', prefixIcon: Icon(Icons.search), isDense: true),
          ),
        ),
        Expanded(
          child: TabBarView(controller: _tabs, children: [
            _chatsList(me.id),
            _contactsList(),
          ]),
        ),
      ]),
      floatingActionButton: _tabs.index == 1
          ? FloatingActionButton(backgroundColor: K.turquoise, foregroundColor: K.black, onPressed: _addContact, child: const Icon(Icons.person_add_alt_1))
          : null,
    );
  }

  Widget _chatsList(String myId) {
    if (_convs == null) return const Center(child: CircularProgressIndicator());
    final list = _convs!.where((c) => _filter.isEmpty || c.displayTitle(myId).toLowerCase().contains(_filter)).toList();
    if (list.isEmpty) {
      return EmptyState(
        icon: Icons.forum_outlined,
        title: 'Aún no tienes chats',
        subtitle: 'Añade un contacto por su ID de KIVORA y empieza a hablar.',
        action: FilledButton.icon(onPressed: () => _tabs.animateTo(1), icon: const Icon(Icons.people_outline), label: const Text('Ver contactos')),
      );
    }
    return RefreshIndicator(
      onRefresh: _loadConvs,
      child: ListView.builder(
        itemCount: list.length,
        itemBuilder: (_, i) {
          final c = list[i];
          final lm = c.lastMessage;
          String preview = '';
          if (lm != null) {
            if (lm.deleted) {
              preview = 'Mensaje eliminado';
            } else if (lm.kind == 'system') {
              preview = lm.body;
            } else {
              final mine = lm.senderId == myId;
              final who = c.isGroup && !mine ? '${c.members.where((m) => m.id == lm.senderId).firstOrNull?.displayName.split(' ').first ?? ''}: ' : '';
              preview = '${mine ? 'Tú: ' : who}${messagePreview(lm.kind, lm.body)}';
            }
          }
          return ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            leading: KAvatar(name: c.displayTitle(myId), color: c.avatarColor(myId), icon: c.isGroup ? Icons.groups : null),
            title: Text(c.displayTitle(myId), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Text(preview, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: K.textDim, fontStyle: lm?.deleted == true ? FontStyle.italic : null)),
            trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(timeLabel(c.lastMessageAt), style: TextStyle(fontSize: 12, color: c.unread > 0 ? K.turquoise : K.textDim)),
              const SizedBox(height: 4),
              if (c.unread > 0)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(color: K.turquoise, borderRadius: BorderRadius.circular(99)),
                  child: Text('${c.unread}', style: const TextStyle(color: K.black, fontSize: 12, fontWeight: FontWeight.w800)),
                ),
            ]),
            onTap: () async {
              await Navigator.push(context, MaterialPageRoute(builder: (_) => ChatScreen(conversation: c)));
              _loadConvs();
            },
          );
        },
      ),
    );
  }

  Widget _contactsList() {
    if (_contacts == null) return const Center(child: CircularProgressIndicator());
    final list = _contacts!.where((u) => _filter.isEmpty || u.shownName.toLowerCase().contains(_filter) || u.kivoraId.toLowerCase().contains(_filter)).toList();
    if (list.isEmpty) {
      return EmptyState(
        icon: Icons.people_outline,
        title: 'Sin contactos todavía',
        subtitle: 'Invita a tus amigos por WhatsApp o SMS. Cuando se registren, añádelos con su ID de KIVORA (por ejemplo @ana).',
        action: Column(mainAxisSize: MainAxisSize.min, children: [
          FilledButton.icon(
            onPressed: () async {
              await Navigator.push(context, MaterialPageRoute(builder: (_) => const AgendaScreen()));
              _loadContacts();
            },
            icon: const Icon(Icons.contacts_outlined),
            label: const Text('Buscar en mi agenda'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () { final s = context.read<Session>(); shareInvite(s.serverUrl, s.me!.kivoraId); },
            icon: const Icon(Icons.share_outlined),
            label: const Text('Invitar amigos'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(onPressed: _addContact, icon: const Icon(Icons.person_add_alt), label: const Text('Añadir por ID')),
        ]),
      );
    }
    return RefreshIndicator(
      onRefresh: _loadContacts,
      child: ListView.builder(
        itemCount: list.length,
        itemBuilder: (_, i) {
          final u = list[i];
          return ListTile(
            leading: KAvatar(name: u.shownName, color: u.avatarColor),
            title: Text(u.shownName, style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Text('@${u.kivoraId}${u.mutual ? ' · contacto mutuo' : ''}', style: const TextStyle(color: K.textDim)),
            onTap: () => _openDirect(u),
            trailing: PopupMenuButton<String>(
              onSelected: (v) async {
                final api = context.read<Session>().api;
                try {
                  if (v == 'profile') {
                    Navigator.push(context, MaterialPageRoute(builder: (_) => ProfileView(kivoraId: u.kivoraId)));
                  } else if (v == 'remove') {
                    await api.delete('/v1/contacts/${u.id}');
                    _loadContacts();
                  } else if (v == 'block') {
                    await api.post('/v1/blocks', {'userId': u.id});
                    if (mounted) showInfo(context, '${u.shownName} bloqueado');
                  }
                } catch (e) {
                  if (mounted) showError(context, e);
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'profile', child: Text('Ver perfil')),
                PopupMenuItem(value: 'remove', child: Text('Eliminar contacto')),
                PopupMenuItem(value: 'block', child: Text('Bloquear')),
              ],
            ),
          );
        },
      ),
    );
  }
}
