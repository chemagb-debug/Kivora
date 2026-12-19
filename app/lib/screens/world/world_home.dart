import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../../core/models.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../ui/widgets.dart';
import 'profile_view.dart';

const interestLabels = {
  'musica': '🎵 Música', 'viajes': '✈️ Viajes', 'ciencia': '🔬 Ciencia', 'tecnologia': '💻 Tecnología', 'deportes': '⚽ Deportes',
  'entretenimiento': '🎬 Entretenimiento', 'gastronomia': '🍳 Gastronomía', 'gaming': '🎮 Gaming', 'cine': '🍿 Cine', 'arte': '🎨 Arte',
  'humor': '😂 Humor', 'actualidad': '📰 Actualidad', 'moda': '👗 Moda', 'naturaleza': '🌿 Naturaleza',
};

class WorldHome extends StatefulWidget {
  const WorldHome({super.key});
  @override
  State<WorldHome> createState() => _WorldHomeState();
}

class _WorldHomeState extends State<WorldHome> {
  List<PublicUser>? _discover;
  List<PublicUser>? _results;
  Set<String> _myInterests = {};
  String? _filter;
  final _search = TextEditingController();
  Timer? _debounce;

  Session get _s => context.read<Session>();

  @override
  void initState() {
    super.initState();
    _loadInterests();
    _loadDiscover();
  }

  Future<void> _loadInterests() async {
    try {
      final r = await _s.api.get('/v1/me/interests');
      if (mounted) setState(() => _myInterests = (r['interests'] as List).map((e) => e.toString()).toSet());
    } catch (_) {}
  }

  Future<void> _loadDiscover() async {
    try {
      final r = await _s.api.get('/v1/world/discover', query: {if (_filter != null) 'interest': _filter!});
      if (mounted) setState(() => _discover = (r['users'] as List).map((e) => PublicUser.fromJson(e)).toList());
    } catch (e) {
      if (mounted) {
        setState(() => _discover ??= []);
        showError(context, e);
      }
    }
  }

  void _onSearch(String q) {
    _debounce?.cancel();
    if (q.trim().isEmpty) return setState(() => _results = null);
    _debounce = Timer(const Duration(milliseconds: 350), () async {
      try {
        final r = await _s.api.get('/v1/users/search', query: {'q': q.trim()});
        if (mounted) setState(() => _results = (r['users'] as List).map((e) => PublicUser.fromJson(e)).toList());
      } catch (_) {}
    });
  }

  Future<void> _editInterests() async {
    final sel = {..._myInterests};
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Tus intereses', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              const Text('Personalizan tu descubrimiento. Tú decides qué ves.', style: TextStyle(color: K.textDim)),
              const SizedBox(height: 16),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final e in interestLabels.entries)
                  FilterChip(
                    label: Text(e.value),
                    selected: sel.contains(e.key),
                    selectedColor: K.pink.withValues(alpha: 0.3),
                    onSelected: (v) => setS(() => v ? sel.add(e.key) : sel.remove(e.key)),
                  ),
              ]),
              const SizedBox(height: 20),
              GradientButton(label: 'Guardar', gradient: K.worldGrad, onPressed: () => Navigator.pop(ctx, true)),
            ]),
          ),
        ),
      ),
    );
    if (ok != true) return;
    try {
      await _s.api.put('/v1/me/interests', {'interests': sel.toList()});
      setState(() => _myInterests = sel);
      _loadDiscover();
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AuroraBackground(
      colors: const [K.violet, K.pink, Color(0xFFF97316)],
      child: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: _loadDiscover,
          child: CustomScrollView(slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    const GradientText('WORLD', gradient: K.worldGrad, style: TextStyle(fontSize: 30, fontWeight: FontWeight.w900, letterSpacing: 2)),
                    const Spacer(),
                    IconButton(tooltip: 'Mis intereses', icon: const Icon(Icons.tune), onPressed: _editInterests),
                    IconButton(
                      tooltip: 'Mi perfil público',
                      icon: const Icon(Icons.account_circle_outlined),
                      onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ProfileView(kivoraId: _s.me!.kivoraId))),
                    ),
                  ]),
                  const Text('Descubre personas de todo el mundo. Sin necesitar seguidores.', style: TextStyle(color: K.textDim)),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _search,
                    onChanged: _onSearch,
                    decoration: InputDecoration(
                      hintText: 'Buscar personas por nombre o @id',
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: _search.text.isEmpty ? null : IconButton(icon: const Icon(Icons.close), onPressed: () { _search.clear(); _onSearch(''); }),
                    ),
                  ),
                ]),
              ),
            ),
            if (_results != null) ...[
              SliverToBoxAdapter(child: _sectionTitle('Resultados')),
              if (_results!.isEmpty)
                const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.all(24), child: Text('Nadie coincide con tu búsqueda', style: TextStyle(color: K.textDim))))
              else
                SliverList.builder(itemCount: _results!.length, itemBuilder: (_, i) => _personTile(_results![i])),
            ] else ...[
              SliverToBoxAdapter(child: _sectionTitle('Próximamente en WORLD')),
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 120,
                  child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16), children: const [
                    _SoonCard('LIVE', 'Directos', Icons.sensors, [Color(0xFFEF4444), Color(0xFFEC4899)]),
                    _SoonCard('SHORTS', 'Vídeos verticales', Icons.slow_motion_video, [Color(0xFF8B5CF6), Color(0xFF3B82F6)]),
                    _SoonCard('CHANNELS', 'Canales', Icons.campaign_outlined, [Color(0xFF0EA5E9), Color(0xFF14B8A6)]),
                    _SoonCard('COMMUNITIES', 'Comunidades', Icons.diversity_3, [Color(0xFFF59E0B), Color(0xFFEF4444)]),
                  ]),
                ),
              ),
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 56,
                  child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.fromLTRB(16, 12, 16, 0), children: [
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(label: const Text('Para ti'), selected: _filter == null, onSelected: (_) { setState(() => _filter = null); _loadDiscover(); }),
                    ),
                    for (final e in interestLabels.entries)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(label: Text(e.value), selected: _filter == e.key, onSelected: (_) { setState(() => _filter = e.key); _loadDiscover(); }),
                      ),
                  ]),
                ),
              ),
              SliverToBoxAdapter(child: _sectionTitle('Descubrir personas')),
              if (_discover == null)
                const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator())))
              else if (_discover!.isEmpty)
                SliverToBoxAdapter(
                  child: EmptyState(
                    icon: Icons.travel_explore,
                    title: 'Aún no hay perfiles que mostrar',
                    subtitle: _myInterests.isEmpty ? 'Elige tus intereses para personalizar lo que descubres.' : 'Vuelve más tarde: cada día se une gente nueva.',
                    action: _myInterests.isEmpty ? FilledButton(onPressed: _editInterests, child: const Text('Elegir intereses')) : null,
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                  sliver: SliverGrid.builder(
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, mainAxisSpacing: 12, crossAxisSpacing: 12, childAspectRatio: 0.82),
                    itemCount: _discover!.length,
                    itemBuilder: (_, i) => _personCard(_discover![i]),
                  ),
                ),
            ],
          ]),
        ),
      ),
    );
  }

  Widget _sectionTitle(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 22, 20, 10),
        child: Text(t, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
      );

  void _open(PublicUser u) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => ProfileView(kivoraId: u.kivoraId)));
    _loadDiscover();
  }

  Widget _personTile(PublicUser u) => ListTile(
        leading: KAvatar(name: u.displayName, color: u.avatarColor),
        title: Text(u.displayName, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text('@${u.kivoraId}', style: const TextStyle(color: K.textDim)),
        onTap: () => _open(u),
      );

  Widget _personCard(PublicUser u) => Glass(
        padding: const EdgeInsets.all(14),
        onTap: () => _open(u),
        child: Column(children: [
          const SizedBox(height: 6),
          KAvatar(name: u.displayName, color: u.avatarColor, size: 64),
          const SizedBox(height: 10),
          Text(u.displayName, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
          Text('@${u.kivoraId}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: K.textDim, fontSize: 12)),
          const SizedBox(height: 6),
          Expanded(
            child: Text(
              u.bio.isNotEmpty ? u.bio : u.interests.map((i) => interestLabels[i] ?? i).take(3).join('  '),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(color: K.textDim, fontSize: 12),
            ),
          ),
          const Text('Ver perfil', style: TextStyle(color: K.pink, fontWeight: FontWeight.w700, fontSize: 13)),
        ]),
      );
}

class _SoonCard extends StatelessWidget {
  final String title, subtitle;
  final IconData icon;
  final List<Color> colors;
  const _SoonCard(this.title, this.subtitle, this.icon, this.colors);
  @override
  Widget build(BuildContext context) => Container(
        width: 150,
        margin: const EdgeInsets.symmetric(horizontal: 4),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(gradient: LinearGradient(colors: colors), borderRadius: BorderRadius.circular(18)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [Icon(icon, color: Colors.white), const Spacer(), const Pill('Fase 3', color: Colors.white)]),
          const Spacer(),
          Text(title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, letterSpacing: 1)),
          Text(subtitle, style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 12)),
        ]),
      );
}
