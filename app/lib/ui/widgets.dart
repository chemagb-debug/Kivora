import 'package:share_plus/share_plus.dart';
import 'dart:ui';
import 'package:material_ui/material_ui.dart';
import '../core/api.dart';
import '../core/models.dart';
import '../core/theme.dart';

/// Tarjeta tipo cristal (blur + borde translúcido).
class Glass extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  final double radius;
  final Gradient? gradient;
  final VoidCallback? onTap;
  const Glass({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.radius = 20, this.gradient, this.onTap});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            child: Container(
              padding: padding,
              decoration: BoxDecoration(
                gradient: gradient ?? LinearGradient(colors: [Colors.white.withValues(alpha: 0.07), Colors.white.withValues(alpha: 0.03)], begin: Alignment.topLeft, end: Alignment.bottomRight),
                borderRadius: BorderRadius.circular(radius),
                border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
              ),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

/// Fondo con halos de color difuminados.
class AuroraBackground extends StatelessWidget {
  final Widget child;
  final List<Color> colors;
  const AuroraBackground({super.key, required this.child, this.colors = const [K.purple, K.neonBlue, K.turquoise]});

  @override
  Widget build(BuildContext context) {
    return Stack(children: [
      const Positioned.fill(child: ColoredBox(color: K.black)),
      Positioned(top: -120, left: -80, child: _blob(colors[0], 320)),
      Positioned(top: 160, right: -140, child: _blob(colors[1], 300)),
      Positioned(bottom: -140, left: 40, child: _blob(colors[2 % colors.length], 280)),
      Positioned.fill(child: BackdropFilter(filter: ImageFilter.blur(sigmaX: 60, sigmaY: 60), child: const SizedBox())),
      Positioned.fill(child: child),
    ]);
  }

  Widget _blob(Color c, double size) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(shape: BoxShape.circle, gradient: RadialGradient(colors: [c.withValues(alpha: 0.45), c.withValues(alpha: 0)])),
      );
}

class KLogo extends StatelessWidget {
  final double size;
  const KLogo({super.key, this.size = 72});
  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: K.brand,
        borderRadius: BorderRadius.circular(size * 0.3),
        boxShadow: [BoxShadow(color: K.purple.withValues(alpha: 0.5), blurRadius: size * 0.5, spreadRadius: -size * 0.1)],
      ),
      alignment: Alignment.center,
      child: Text('K', style: TextStyle(fontSize: size * 0.55, fontWeight: FontWeight.w900, color: Colors.white, height: 1)),
    );
  }
}

class GradientText extends StatelessWidget {
  final String text;
  final TextStyle style;
  final Gradient gradient;
  const GradientText(this.text, {super.key, required this.style, this.gradient = K.brand});
  @override
  Widget build(BuildContext context) => ShaderMask(
        shaderCallback: (r) => gradient.createShader(Rect.fromLTWH(0, 0, r.width, r.height)),
        child: Text(text, style: style.copyWith(color: Colors.white)),
      );
}

class GradientButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final bool loading;
  final Gradient gradient;
  final IconData? icon;
  const GradientButton({super.key, required this.label, this.onPressed, this.loading = false, this.gradient = K.brand, this.icon});

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null && !loading;
    return Opacity(
      opacity: enabled ? 1 : 0.6,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: gradient,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [BoxShadow(color: K.purple.withValues(alpha: 0.35), blurRadius: 24, offset: const Offset(0, 8), spreadRadius: -8)],
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: enabled ? onPressed : null,
            child: SizedBox(
              height: 54,
              child: Center(
                child: loading
                    ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                    : Row(mainAxisSize: MainAxisSize.min, children: [
                        if (icon != null) ...[Icon(icon, color: Colors.white, size: 20), const SizedBox(width: 8)],
                        Text(label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 16)),
                      ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class KAvatar extends StatelessWidget {
  final String name;
  final String? color;
  final double size;
  final IconData? icon;
  const KAvatar({super.key, required this.name, this.color, this.size = 44, this.icon});

  @override
  Widget build(BuildContext context) {
    final c = parseHex(color);
    final initials = name.trim().isEmpty
        ? '?'
        : name.trim().split(RegExp(r'\s+')).take(2).map((w) => w.characters.first.toUpperCase()).join();
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(colors: [c, Color.lerp(c, K.black, 0.45)!], begin: Alignment.topLeft, end: Alignment.bottomRight),
        border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
      ),
      alignment: Alignment.center,
      child: icon != null
          ? Icon(icon, color: Colors.white, size: size * 0.5)
          : Text(initials, style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: size * 0.36)),
    );
  }
}

class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? action;
  const EmptyState({super.key, required this.icon, required this.title, this.subtitle, this.action});
  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 56, color: K.textDim.withValues(alpha: 0.6)),
          const SizedBox(height: 16),
          Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
          if (subtitle != null) ...[
            const SizedBox(height: 8),
            Text(subtitle!, textAlign: TextAlign.center, style: const TextStyle(color: K.textDim)),
          ],
          if (action != null) ...[const SizedBox(height: 20), action!],
        ]),
      ),
    );
  }
}

void showError(BuildContext context, Object e) {
  final msg = e is ApiException ? e.message : 'Algo ha fallado. Inténtalo de nuevo.';
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
}

void showInfo(BuildContext context, String msg) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
}

/// Pequeña etiqueta de estado (p. ej. "Fase 2", "Requiere proveedor").
class Pill extends StatelessWidget {
  final String text;
  final Color color;
  const Pill(this.text, {super.key, this.color = K.purple});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(color: color.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(99), border: Border.all(color: color.withValues(alpha: 0.4))),
        child: Text(text, style: TextStyle(color: Color.lerp(color, Colors.white, 0.4), fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 0.3)),
      );
}

String timeLabel(DateTime t) {
  final now = DateTime.now();
  String two(int n) => n.toString().padLeft(2, '0');
  if (now.year == t.year && now.month == t.month && now.day == t.day) return '${two(t.hour)}:${two(t.minute)}';
  final diff = DateTime(now.year, now.month, now.day).difference(DateTime(t.year, t.month, t.day)).inDays;
  if (diff == 1) return 'Ayer';
  if (diff < 7) return const ['lun', 'mar', 'mié', 'jue', 'vie', 'sáb', 'dom'][t.weekday - 1];
  return '${two(t.day)}/${two(t.month)}/${t.year % 100}';
}

/// Comparte una invitación a KIVORA (WhatsApp, SMS, Telegram…) con el enlace público del servidor.
Future<void> shareInvite(String serverUrl, String kivoraId) async {
  final base = serverUrl.endsWith('/') ? serverUrl.substring(0, serverUrl.length - 1) : serverUrl;
  final link = '$base/i/$kivoraId';
  await SharePlus.instance.share(ShareParams(
    text: 'Te invito a KIVORA 👋 Mi ID es @$kivoraId. Instala la app y añádeme: $link',
    subject: 'Invitación a KIVORA',
  ));
}
