import 'dart:async';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../../core/models.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../ui/widgets.dart';
import 'group_info_screen.dart';
import '../world/profile_view.dart';

class ChatScreen extends StatefulWidget {
  final Conversation conversation;
  const ChatScreen({super.key, required this.conversation});
  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  late Conversation _conv = widget.conversation;
  final List<ChatMessage> _messages = []; // más reciente primero
  final _input = TextEditingController();
  final _scroll = ScrollController();
  bool _loading = true, _loadingMore = false, _hasMore = true, _sending = false;
  ChatMessage? _replyTo, _editing;
  StreamSubscription? _sub;
  Timer? _typingTimer;
  DateTime _lastTypingSent = DateTime(2000);
  final Map<String, DateTime> _typing = {};

  Session get _s => context.read<Session>();
  String get _myId => _s.me!.id;

  @override
  void initState() {
    super.initState();
    _load();
    _scroll.addListener(() {
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 200) _loadMore();
    });
    _sub = _s.realtime.events.listen(_onEvent);
    _typingTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      final now = DateTime.now();
      final before = _typing.length;
      _typing.removeWhere((_, t) => now.difference(t).inSeconds > 4);
      if (before != _typing.length && mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _typingTimer?.cancel();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onEvent(Map<String, dynamic> e) {
    if (e['conversationId'] != _conv.id && e['type'] != 'ready') return;
    switch (e['type']) {
      case 'chat.message':
        final m = ChatMessage.fromJson(e['message']);
        if (_messages.any((x) => x.id == m.id)) return;
        setState(() {
          _messages.insert(0, m);
          if (m.senderId != null) _typing.remove(m.senderId);
        });
        if (m.senderId != _myId) _markRead();
        break;
      case 'chat.message.updated':
        final m = ChatMessage.fromJson(e['message']);
        final i = _messages.indexWhere((x) => x.id == m.id);
        if (i >= 0) setState(() => _messages[i] = m);
        break;
      case 'chat.typing':
        if (e['userId'] != _myId) setState(() => _typing[e['userId']] = DateTime.now());
        break;
      case 'chat.conversation.updated':
        _reloadConv();
        break;
      case 'ready':
        _load(); // reconectado: recupera lo que se haya perdido
        break;
    }
  }

  Future<void> _reloadConv() async {
    try {
      final r = await _s.api.get('/v1/conversations/${_conv.id}');
      if (mounted) setState(() => _conv = Conversation.fromJson(r['conversation']));
    } catch (e) {
      // Si ya no somos miembros, salimos del chat
      if (mounted) Navigator.of(context).maybePop();
    }
  }

  Future<void> _load() async {
    try {
      final r = await _s.api.get('/v1/conversations/${_conv.id}/messages', query: {'limit': '50'});
      final list = (r['messages'] as List).map((e) => ChatMessage.fromJson(e)).toList().reversed.toList();
      if (!mounted) return;
      setState(() {
        _messages
          ..clear()
          ..addAll(list);
        _hasMore = r['hasMore'] == true;
        _loading = false;
      });
      _markRead();
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        showError(context, e);
      }
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore || _messages.isEmpty) return;
    _loadingMore = true;
    try {
      final r = await _s.api.get('/v1/conversations/${_conv.id}/messages', query: {'limit': '50', 'before': _messages.last.id});
      final list = (r['messages'] as List).map((e) => ChatMessage.fromJson(e)).toList().reversed;
      if (mounted) setState(() { _messages.addAll(list); _hasMore = r['hasMore'] == true; });
    } catch (_) {
    } finally {
      _loadingMore = false;
    }
  }

  void _markRead() {
    _s.api.post('/v1/conversations/${_conv.id}/read').catchError((_) => null);
  }

  void _onTyping(String _) {
    if (DateTime.now().difference(_lastTypingSent).inSeconds >= 3) {
      _lastTypingSent = DateTime.now();
      _s.realtime.send({'type': 'typing', 'conversationId': _conv.id});
    }
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      if (_editing != null) {
        final r = await _s.api.patch('/v1/messages/${_editing!.id}', {'body': text});
        final m = ChatMessage.fromJson(r['message']);
        final i = _messages.indexWhere((x) => x.id == m.id);
        if (i >= 0) _messages[i] = m;
        _editing = null;
      } else {
        final r = await _s.api.post('/v1/conversations/${_conv.id}/messages', {'body': text, if (_replyTo != null) 'replyToId': _replyTo!.id});
        final m = ChatMessage.fromJson(r['message']);
        if (!_messages.any((x) => x.id == m.id)) _messages.insert(0, m);
        _replyTo = null;
      }
      _input.clear();
      if (_scroll.hasClients) _scroll.animateTo(0, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  String _nameOf(String? userId) {
    if (userId == _myId) return 'Tú';
    return _conv.members.where((m) => m.id == userId).firstOrNull?.displayName ?? 'Antiguo miembro';
  }

  void _actions(ChatMessage m) {
    final mine = m.senderId == _myId;
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(Icons.reply), title: const Text('Responder'), onTap: () { Navigator.pop(ctx); setState(() { _replyTo = m; _editing = null; }); }),
          ListTile(leading: const Icon(Icons.copy), title: const Text('Copiar'), onTap: () { Navigator.pop(ctx); Clipboard.setData(ClipboardData(text: m.body)); showInfo(context, 'Copiado'); }),
          if (mine) ListTile(leading: const Icon(Icons.edit_outlined), title: const Text('Editar'), onTap: () { Navigator.pop(ctx); setState(() { _editing = m; _replyTo = null; _input.text = m.body; }); }),
          if (mine)
            ListTile(
              leading: const Icon(Icons.delete_outline, color: K.danger),
              title: const Text('Eliminar para todos', style: TextStyle(color: K.danger)),
              onTap: () async {
                Navigator.pop(ctx);
                try {
                  final r = await _s.api.delete('/v1/messages/${m.id}');
                  final u = ChatMessage.fromJson(r['message']);
                  final i = _messages.indexWhere((x) => x.id == u.id);
                  if (i >= 0 && mounted) setState(() => _messages[i] = u);
                } catch (e) {
                  if (mounted) showError(context, e);
                }
              },
            ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final other = _conv.other(_myId);
    final typingNames = _typing.keys.map(_nameOf).toList();
    return Scaffold(
      backgroundColor: K.black,
      appBar: AppBar(
        backgroundColor: K.graphite,
        titleSpacing: 0,
        title: InkWell(
          onTap: () async {
            if (_conv.isGroup) {
              await Navigator.push(context, MaterialPageRoute(builder: (_) => GroupInfoScreen(conversation: _conv)));
              _reloadConv();
            } else if (other != null) {
              Navigator.push(context, MaterialPageRoute(builder: (_) => ProfileView(kivoraId: other.kivoraId)));
            }
          },
          child: Row(children: [
            KAvatar(name: _conv.displayTitle(_myId), color: _conv.avatarColor(_myId), size: 38, icon: _conv.isGroup ? Icons.groups : null),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(_conv.displayTitle(_myId), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                Text(
                  typingNames.isNotEmpty
                      ? (_conv.isGroup ? '${typingNames.join(', ')} escribiendo…' : 'escribiendo…')
                      : (_conv.isGroup ? '${_conv.members.length} miembros' : '@${other?.kivoraId ?? ''}'),
                  style: TextStyle(fontSize: 12, color: typingNames.isNotEmpty ? K.turquoise : K.textDim, fontWeight: FontWeight.w400),
                ),
              ]),
            ),
          ]),
        ),
      ),
      body: Column(children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 16),
          color: K.graphite,
          child: const Text('Cifrado en tránsito (TLS). El cifrado de extremo a extremo llegará en la fase 2.', textAlign: TextAlign.center, style: TextStyle(fontSize: 11, color: K.textDim)),
        ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _messages.isEmpty
                  ? const EmptyState(icon: Icons.waving_hand_outlined, title: 'Di hola 👋', subtitle: 'Este es el principio de vuestra conversación.')
                  : ListView.builder(
                      controller: _scroll,
                      reverse: true,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      itemCount: _messages.length,
                      itemBuilder: (_, i) {
                        final m = _messages[i];
                        final prev = i + 1 < _messages.length ? _messages[i + 1] : null;
                        final showDay = prev == null || prev.createdAt.day != m.createdAt.day || prev.createdAt.month != m.createdAt.month;
                        final showName = _conv.isGroup && m.senderId != _myId && (prev == null || prev.senderId != m.senderId || prev.kind == 'system');
                        return Column(children: [
                          if (showDay) _DayChip(m.createdAt),
                          m.kind == 'system'
                              ? _SystemLine(m.body)
                              : _Bubble(
                                  message: m,
                                  mine: m.senderId == _myId,
                                  senderName: showName ? _nameOf(m.senderId) : null,
                                  senderColor: _conv.members.where((x) => x.id == m.senderId).firstOrNull?.avatarColor,
                                  replyName: m.replyTo == null ? null : _nameOf(m.replyTo!.senderId),
                                  onLongPress: m.deleted ? null : () => _actions(m),
                                ),
                        ]);
                      },
                    ),
        ),
        _composer(),
      ]),
    );
  }

  Widget _composer() {
    final ctx = _replyTo ?? _editing;
    return Container(
      color: K.graphite,
      padding: EdgeInsets.fromLTRB(8, 8, 8, 8 + MediaQuery.of(context).padding.bottom),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        if (ctx != null)
          Container(
            margin: const EdgeInsets.only(bottom: 8, left: 4, right: 4),
            padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
            decoration: BoxDecoration(color: K.surface, borderRadius: BorderRadius.circular(12), border: const Border(left: BorderSide(color: K.turquoise, width: 3))),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(_editing != null ? 'Editando mensaje' : 'Respondiendo a ${_nameOf(ctx.senderId)}', style: const TextStyle(color: K.turquoise, fontSize: 12, fontWeight: FontWeight.w700)),
                  Text(ctx.body, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: K.textDim)),
                ]),
              ),
              IconButton(icon: const Icon(Icons.close, size: 18), onPressed: () => setState(() { if (_editing != null) _input.clear(); _replyTo = null; _editing = null; })),
            ]),
          ),
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(
            child: TextField(
              controller: _input,
              onChanged: _onTyping,
              minLines: 1,
              maxLines: 5,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                hintText: 'Mensaje',
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
                focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: const BorderSide(color: K.turquoise)),
                fillColor: K.surface2,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Container(
            decoration: const BoxDecoration(gradient: K.privateGrad, shape: BoxShape.circle),
            child: IconButton(
              icon: _sending
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : Icon(_editing != null ? Icons.check : Icons.send_rounded, color: Colors.white),
              onPressed: _send,
            ),
          ),
        ]),
      ]),
    );
  }
}

class _Bubble extends StatelessWidget {
  final ChatMessage message;
  final bool mine;
  final String? senderName, senderColor, replyName;
  final VoidCallback? onLongPress;
  const _Bubble({required this.message, required this.mine, this.senderName, this.senderColor, this.replyName, this.onLongPress});

  @override
  Widget build(BuildContext context) {
    final m = message;
    final t = m.createdAt;
    final time = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: GestureDetector(
        onLongPress: onLongPress,
        child: Container(
          constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.78),
          margin: EdgeInsets.only(top: senderName != null ? 8 : 2, bottom: 2),
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
          decoration: BoxDecoration(
            gradient: mine && !m.deleted ? const LinearGradient(colors: [Color(0xFF0F766E), Color(0xFF1D4ED8)], begin: Alignment.topLeft, end: Alignment.bottomRight) : null,
            color: mine && !m.deleted ? null : K.surface,
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(18),
              topRight: const Radius.circular(18),
              bottomLeft: Radius.circular(mine ? 18 : 4),
              bottomRight: Radius.circular(mine ? 4 : 18),
            ),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            if (senderName != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Text(senderName!, style: TextStyle(color: parseHex(senderColor, K.turquoise), fontWeight: FontWeight.w700, fontSize: 13)),
              ),
            if (m.replyTo != null && !m.deleted)
              Container(
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
                decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.25), borderRadius: BorderRadius.circular(8), border: const Border(left: BorderSide(color: K.cyan, width: 3))),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(replyName ?? '', style: const TextStyle(color: K.cyan, fontSize: 12, fontWeight: FontWeight.w700)),
                  Text(m.replyTo!.body.isEmpty ? 'Mensaje eliminado' : m.replyTo!.body, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, color: Color(0xCCFFFFFF))),
                ]),
              ),
            Wrap(alignment: WrapAlignment.end, crossAxisAlignment: WrapCrossAlignment.end, spacing: 8, children: [
              Text(
                m.deleted ? 'Mensaje eliminado' : m.body,
                style: TextStyle(fontSize: 15.5, height: 1.3, fontStyle: m.deleted ? FontStyle.italic : null, color: m.deleted ? K.textDim : K.text),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('${m.editedAt != null && !m.deleted ? 'editado · ' : ''}$time', style: TextStyle(fontSize: 11, color: Colors.white.withValues(alpha: 0.6))),
              ),
            ]),
          ]),
        ),
      ),
    );
  }
}

class _SystemLine extends StatelessWidget {
  final String text;
  const _SystemLine(this.text);
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(color: K.surface.withValues(alpha: 0.7), borderRadius: BorderRadius.circular(12)),
            child: Text(text, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, color: K.textDim)),
          ),
        ),
      );
}

class _DayChip extends StatelessWidget {
  final DateTime d;
  const _DayChip(this.d);
  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(d.year, d.month, d.day);
    final diff = today.difference(day).inDays;
    final label = diff == 0 ? 'Hoy' : diff == 1 ? 'Ayer' : '${d.day}/${d.month}/${d.year}';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Center(child: Pill(label, color: K.textDim)),
    );
  }
}
