import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../../core/models.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../ui/widgets.dart';
import '../private/chat_screen.dart';
import 'world_home.dart' show interestLabels;

class ProfileView extends StatefulWidget {
  final String kivoraId;
  const ProfileView({super.key, required this.kivoraId});
  @override
  State<ProfileView> createState() => _ProfileViewState();
}

class _ProfileViewState extends State<ProfileView> {
  Map<String, dynamic>? _p;
  String? _error;
  bool _busy = false;
  Session get _s => context.read<Session>();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await _s.api.get('/v1/users/${widget.kivoraId}');
      if (mounted) setState(() => _p = r['profile']);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _run(Future<void> Function() f) async {
    setState(() => _busy = true);
    try {
      await f();
      await _load();
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _message() async {
    final p = _p!;
    await _run(() async {
      if (p['isContact'] != true) await _s.api.post('/v1/contacts', {'kivoraId': p['kivoraId']});
      final r = await _s.api.post('/v1/conversations/direct', {'userId': p['id']});
      if (!mounted) return;
      Navigator.push(context, MaterialPageRoute(builder: (_) => ChatScreen(conversation: Conversation.fromJson(r['conversation']))));
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) return Scaffold(appBar: AppBar(), body: EmptyState(icon: Icons.person_off_outlined, title: 'Perfil no disponible', subtitle: _error));
    if (_p == null) return Scaffold(appBar: AppBar(), body: const Center(child: CircularProgressIndicator()));
    final p = _p!;
    final isMe = p['isMe'] == true;
    final following = p['isFollowing'] == true;
    final interests = (p['interests'] as List? ?? []).map((e) => e.toString()).toList();
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(actions: [
        if (!isMe)
          PopupMenuButton<String>(
            onSelected: (v) => _run(() async {
              if (v == 'block') await _s.api.post('/v1/blocks', {'userId': p['id']});
              if (v == 'unblock') await _s.api.delete('/v1/blocks/${p['id']}');
              if (v == 'contact') await _s.api.post('/v1/contacts', {'kivoraId': p['kivoraId']});
            }),
            itemBuilder: (_) => [
              if (p['isContact'] != true) const PopupMenuItem(value: 'contact', child: Text('Añadir a contactos')),
              PopupMenuItem(value: p['blockedByMe'] == true ? 'unblock' : 'block', child: Text(p['blockedByMe'] == true ? 'Desbloquear' : 'Bloquear')),
            ],
          ),
      ]),
      body: ListView(padding: EdgeInsets.zero, children: [
        Container(
          height: 190,
          decoration: BoxDecoration(gradient: LinearGradient(colors: [parseHex(p['avatarColor']), K.pink.withValues(alpha: 0.6), K.black], begin: Alignment.topLeft, end: Alignment.bottomCenter)),
        ),
        Transform.translate(
          offset: const Offset(0, -50),
          child: Column(children: [
            Container(
              padding: const EdgeInsets.all(4),
              decoration: const BoxDecoration(color: K.black, shape: BoxShape.circle),
              child: KAvatar(name: p['displayName'], color: p['avatarColor'], size: 96),
            ),
            const SizedBox(height: 12),
            Text(p['displayName'], style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
            Text('@${p['kivoraId']}', style: const TextStyle(color: K.textDim)),
            if (p['followsYou'] == true) const Padding(padding: EdgeInsets.only(top: 6), child: Pill('Te sigue', color: K.pink)),
            const SizedBox(height: 18),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              _stat('${p['followers']}', 'Seguidores'),
              Container(width: 1, height: 30, color: K.stroke, margin: const EdgeInsets.symmetric(horizontal: 28)),
              _stat('${p['following']}', 'Siguiendo'),
            ]),
            if ((p['bio'] as String? ?? '').isNotEmpty)
              Padding(padding: const EdgeInsets.fromLTRB(32, 18, 32, 0), child: Text(p['bio'], textAlign: TextAlign.center, style: const TextStyle(height: 1.4))),
            if (interests.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
                child: Wrap(alignment: WrapAlignment.center, spacing: 6, runSpacing: 6, children: [for (final i in interests) Chip(label: Text(interestLabels[i] ?? i, style: const TextStyle(fontSize: 12)))]),
              ),
            const SizedBox(height: 22),
            if (!isMe)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Row(children: [
                  Expanded(
                    child: following
                        ? OutlinedButton(
                            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
                            onPressed: _busy ? null : () => _run(() => _s.api.delete('/v1/users/${p['kivoraId']}/follow')),
                            child: const Text('Siguiendo'),
                          )
                        : GradientButton(label: 'Seguir', gradient: K.worldGrad, loading: _busy, onPressed: p['isPublic'] == true ? () => _run(() => _s.api.post('/v1/users/${p['kivoraId']}/follow')) : null),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
                      onPressed: _busy || p['blockedByMe'] == true ? null : _message,
                      icon: const Icon(Icons.chat_bubble_outline),
                      label: const Text('Mensaje'),
                    ),
                  ),
                ]),
              ),
            if (isMe)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Glass(
                  child: Text(
                    p['isPublic'] == true
                        ? 'Así ven tu perfil público los demás. Tu email, teléfono y fecha de nacimiento nunca se muestran.'
                        : 'Tu perfil es privado: solo lo ven tus contactos y no apareces en WORLD.',
                    style: const TextStyle(color: K.textDim),
                  ),
                ),
              ),
            const SizedBox(height: 22),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 24),
              child: Glass(
                child: Row(children: [
                  Icon(Icons.video_library_outlined, color: K.textDim),
                  SizedBox(width: 12),
                  Expanded(child: Text('Publicaciones, shorts y directos llegarán en la fase 3.', style: TextStyle(color: K.textDim))),
                ]),
              ),
            ),
          ]),
        ),
      ]),
    );
  }

  Widget _stat(String n, String label) => Column(children: [
        Text(n, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
        Text(label, style: const TextStyle(color: K.textDim, fontSize: 12)),
      ]);
}
