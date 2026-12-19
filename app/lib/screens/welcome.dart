import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../ui/widgets.dart';
import 'auth.dart';
import 'server_settings.dart';

class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: AuroraBackground(
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: Alignment.centerRight,
                  child: IconButton(
                    tooltip: 'Servidor',
                    icon: const Icon(Icons.dns_outlined, color: K.textDim),
                    onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ServerSettingsScreen())),
                  ),
                ),
                const Spacer(flex: 2),
                const Center(child: KLogo(size: 96)),
                const SizedBox(height: 28),
                const Center(
                  child: GradientText('KIVORA', style: TextStyle(fontSize: 46, fontWeight: FontWeight.w900, letterSpacing: 6)),
                ),
                const SizedBox(height: 8),
                const Text('EVERYTHING. CONNECTED.', textAlign: TextAlign.center, style: TextStyle(color: K.textDim, letterSpacing: 4, fontSize: 12, fontWeight: FontWeight.w600)),
                const Spacer(),
                const _Feature(icon: Icons.lock_outline, color: K.turquoise, title: 'Private', text: 'Chats y grupos con tu ID KIVORA, sin compartir tu teléfono.'),
                const _Feature(icon: Icons.public, color: K.pink, title: 'World', text: 'Perfiles públicos y descubrimiento sin depender de seguidores.'),
                const _Feature(icon: Icons.terminal, color: K.cyan, title: 'Retro', text: 'Salas de chat anónimas como en 1999. Solo +18.'),
                const Spacer(),
                GradientButton(
                  label: 'Crear cuenta',
                  onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AuthScreen(register: true))),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 54,
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(side: const BorderSide(color: K.stroke), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
                    onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AuthScreen(register: false))),
                    child: const Text('Ya tengo cuenta', style: TextStyle(color: K.text, fontWeight: FontWeight.w600, fontSize: 16)),
                  ),
                ),
                const SizedBox(height: 12),
                Consumer<Session>(
                  builder: (_, s, _) => Text('Servidor: ${s.serverUrl}', textAlign: TextAlign.center, style: const TextStyle(color: K.textDim, fontSize: 11)),
                ),
                const SizedBox(height: 12),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Feature extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title, text;
  const _Feature({required this.icon, required this.color, required this.title, required this.text});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: color.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(12)),
            child: Icon(icon, color: color, size: 20),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
              Text(text, style: const TextStyle(color: K.textDim, fontSize: 13)),
            ]),
          ),
        ]),
      );
}
