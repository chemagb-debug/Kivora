import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../core/session.dart';
import '../core/realtime.dart';
import '../core/theme.dart';
import '../ui/widgets.dart';
import 'home_shell.dart';
import 'roadmap_screen.dart';

class UniverseHub extends StatelessWidget {
  const UniverseHub({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<Session>();
    final tab = context.read<HomeTab>();
    return AuroraBackground(
      child: SafeArea(
        bottom: false,
        child: ListView(padding: const EdgeInsets.fromLTRB(20, 12, 20, 24), children: [
          Row(children: [
            const KLogo(size: 40),
            const SizedBox(width: 12),
            const Expanded(child: GradientText('KIVORA', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900, letterSpacing: 3))),
            StreamBuilder<RtState>(
              stream: s.realtime.states,
              initialData: s.realtime.state,
              builder: (_, snap) {
                final st = snap.data ?? RtState.disconnected;
                final c = st == RtState.connected ? K.turquoise : (st == RtState.connecting ? Colors.amber : K.danger);
                return Tooltip(
                  message: st == RtState.connected ? 'Tiempo real conectado' : 'Reconectando…',
                  child: Container(width: 10, height: 10, decoration: BoxDecoration(color: c, shape: BoxShape.circle, boxShadow: [BoxShadow(color: c, blurRadius: 8)])),
                );
              },
            ),
          ]),
          const SizedBox(height: 28),
          Text('Hola, ${s.me?.displayName ?? ''}', style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800, letterSpacing: -0.5)),
          const SizedBox(height: 4),
          const Text('Elige tu universo', style: TextStyle(color: K.textDim, fontSize: 15)),
          const SizedBox(height: 22),
          _UniverseCard(
            title: 'PRIVATE',
            subtitle: 'Tus chats, contactos y grupos. Discreto y sencillo.',
            icon: Icons.lock_outline,
            gradient: K.privateGrad,
            onTap: () => tab.go(1),
            big: true,
          ),
          const SizedBox(height: 14),
          Row(children: [
            Expanded(child: _UniverseCard(title: 'WORLD', subtitle: 'Descubre personas y perfiles públicos.', icon: Icons.public, gradient: K.worldGrad, onTap: () => tab.go(2))),
            const SizedBox(width: 14),
            Expanded(child: _UniverseCard(title: 'RETRO', subtitle: 'Chat anónimo como en 1999. +18', icon: Icons.terminal, gradient: K.retroGrad, onTap: () => tab.go(3), mono: true)),
          ]),
          const SizedBox(height: 14),
          Row(children: [
            Expanded(
              child: _UniverseCard(
                title: 'AI', subtitle: 'Asistente transversal', icon: Icons.auto_awesome, gradient: K.aiGrad, badge: 'Fase 4',
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const RoadmapScreen(section: RoadmapSection.ai))),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: _UniverseCard(
                title: 'VAULT', subtitle: 'Tu nube personal', icon: Icons.inventory_2_outlined, gradient: K.vaultGrad, badge: 'Fase 5',
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const RoadmapScreen(section: RoadmapSection.vault))),
              ),
            ),
          ]),
          const SizedBox(height: 22),
          Glass(
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const RoadmapScreen(section: RoadmapSection.all))),
            child: const Row(children: [
              Icon(Icons.rocket_launch_outlined, color: K.cyan),
              SizedBox(width: 12),
              Expanded(child: Text('Hoja de ruta: qué funciona ya y qué viene después', style: TextStyle(fontWeight: FontWeight.w600))),
              Icon(Icons.chevron_right, color: K.textDim),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _UniverseCard extends StatelessWidget {
  final String title, subtitle;
  final IconData icon;
  final Gradient gradient;
  final VoidCallback onTap;
  final bool big, mono;
  final String? badge;
  const _UniverseCard({required this.title, required this.subtitle, required this.icon, required this.gradient, required this.onTap, this.big = false, this.mono = false, this.badge});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(24),
        onTap: onTap,
        child: Ink(
          height: big ? 150 : 150,
          decoration: BoxDecoration(
            gradient: gradient,
            borderRadius: BorderRadius.circular(mono ? 4 : 24),
            border: mono ? Border.all(color: Colors.white, width: 2) : null,
          ),
          child: Stack(children: [
            Positioned(right: -10, bottom: -14, child: Icon(icon, size: big ? 130 : 96, color: Colors.white.withValues(alpha: 0.12))),
            Padding(
              padding: const EdgeInsets.all(18),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Icon(icon, color: Colors.white),
                  const Spacer(),
                  if (badge != null) Pill(badge!, color: Colors.white),
                ]),
                const Spacer(),
                Text(title, style: TextStyle(color: Colors.white, fontSize: big ? 26 : 20, fontWeight: FontWeight.w900, letterSpacing: 2, fontFamily: mono ? 'RetroMono' : null)),
                const SizedBox(height: 4),
                Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 13, fontFamily: mono ? 'RetroMono' : null)),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}
