import 'package:material_ui/material_ui.dart';

/// Estética "cibercafé 1999": ventanas grises biseladas, barra de título azul y texto monoespaciado.
class R {
  static const desktop = Color(0xFF008080);
  static const window = Color(0xFFC0C0C0);
  static const dark = Color(0xFF808080);
  static const darker = Color(0xFF404040);
  static const navy = Color(0xFF000080);
  static const titleEnd = Color(0xFF1084D0);
  static const screen = Color(0xFF0A0A0A);
  static const green = Color(0xFF33FF66);
  static const amber = Color(0xFFFFCC33);
  static const mono = 'RetroMono';

  static const text = TextStyle(fontFamily: mono, color: Colors.black, fontSize: 14);
  static const textScreen = TextStyle(fontFamily: mono, color: Color(0xFFE0E0E0), fontSize: 14, height: 1.35);
}

BoxDecoration bevel({bool pressed = false, Color color = R.window}) => BoxDecoration(
      color: color,
      border: Border(
        top: BorderSide(color: pressed ? R.darker : Colors.white, width: 2),
        left: BorderSide(color: pressed ? R.darker : Colors.white, width: 2),
        right: BorderSide(color: pressed ? Colors.white : R.darker, width: 2),
        bottom: BorderSide(color: pressed ? Colors.white : R.darker, width: 2),
      ),
    );

BoxDecoration sunken({Color color = Colors.white}) => BoxDecoration(
      color: color,
      border: const Border(
        top: BorderSide(color: R.dark, width: 2),
        left: BorderSide(color: R.dark, width: 2),
        right: BorderSide(color: Colors.white, width: 2),
        bottom: BorderSide(color: Colors.white, width: 2),
      ),
    );

class RetroWindow extends StatelessWidget {
  final String title;
  final Widget child;
  final VoidCallback? onClose;
  final EdgeInsets padding;
  final List<Widget> titleActions;
  const RetroWindow({super.key, required this.title, required this.child, this.onClose, this.padding = const EdgeInsets.all(10), this.titleActions = const []});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: bevel(),
      padding: const EdgeInsets.all(2),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          height: 28,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          decoration: const BoxDecoration(gradient: LinearGradient(colors: [R.navy, R.titleEnd])),
          child: Row(children: [
            const Icon(Icons.terminal, size: 14, color: Colors.white),
            const SizedBox(width: 6),
            Expanded(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontFamily: R.mono, color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13))),
            ...titleActions,
            if (onClose != null) _TitleButton(icon: Icons.close, onTap: onClose!),
          ]),
        ),
        Flexible(child: Padding(padding: padding, child: child)),
      ]),
    );
  }
}

class _TitleButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  const _TitleButton({required this.icon, required this.onTap});
  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Container(width: 20, height: 18, margin: const EdgeInsets.only(left: 3), decoration: bevel(), child: Icon(icon, size: 12, color: Colors.black)),
      );
}

class RetroTitleIcon extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  final String tooltip;
  const RetroTitleIcon({super.key, required this.icon, required this.onTap, required this.tooltip});
  @override
  Widget build(BuildContext context) => Tooltip(message: tooltip, child: _TitleButton(icon: icon, onTap: onTap));
}

class RetroButton extends StatefulWidget {
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool expand;
  const RetroButton({super.key, required this.label, this.onPressed, this.icon, this.expand = false});
  @override
  State<RetroButton> createState() => _RetroButtonState();
}

class _RetroButtonState extends State<RetroButton> {
  bool _down = false;
  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null;
    return GestureDetector(
      onTapDown: enabled ? (_) => setState(() => _down = true) : null,
      onTapUp: enabled ? (_) => setState(() => _down = false) : null,
      onTapCancel: () => setState(() => _down = false),
      onTap: widget.onPressed,
      child: Container(
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: bevel(pressed: _down),
        child: Row(mainAxisSize: widget.expand ? MainAxisSize.max : MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
          if (widget.icon != null) ...[Icon(widget.icon, size: 16, color: enabled ? Colors.black : R.dark), const SizedBox(width: 6)],
          Text(widget.label, style: R.text.copyWith(fontWeight: FontWeight.bold, color: enabled ? Colors.black : R.dark)),
        ]),
      ),
    );
  }
}

class RetroField extends StatelessWidget {
  final TextEditingController controller;
  final String? hint;
  final bool obscure;
  final int maxLines;
  final int? maxLength;
  final ValueChanged<String>? onSubmitted;
  final ValueChanged<String>? onChanged;
  final TextInputType? keyboardType;
  final FocusNode? focusNode;
  const RetroField({super.key, required this.controller, this.hint, this.obscure = false, this.maxLines = 1, this.maxLength, this.onSubmitted, this.onChanged, this.keyboardType, this.focusNode});
  @override
  Widget build(BuildContext context) => Container(
        decoration: sunken(),
        child: TextField(
          controller: controller,
          focusNode: focusNode,
          obscureText: obscure,
          maxLines: maxLines,
          maxLength: maxLength,
          keyboardType: keyboardType,
          onSubmitted: onSubmitted,
          onChanged: onChanged,
          cursorColor: Colors.black,
          style: R.text,
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: R.text.copyWith(color: R.dark),
            isDense: true,
            filled: true,
            fillColor: Colors.white,
            counterText: '',
            contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
          ),
        ),
      );
}

/// Líneas de barrido tipo monitor CRT.
class Scanlines extends StatelessWidget {
  const Scanlines({super.key});
  @override
  Widget build(BuildContext context) => IgnorePointer(child: CustomPaint(painter: _ScanPainter(), size: Size.infinite));
}

class _ScanPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = Colors.black.withValues(alpha: 0.18);
    for (double y = 0; y < size.height; y += 3) {
      canvas.drawRect(Rect.fromLTWH(0, y, size.width, 1), p);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

const retroCategoryLabels = {
  'general': 'General', 'nocturno': 'Nocturno', 'relaciones': 'Relaciones', 'musica': 'Música', 'viajes': 'Viajes', 'misterio': 'Misterio',
  'debate': 'Debate', 'tecnologia': 'Tecnología', 'gaming': 'Gaming', 'cine': 'Cine', 'deportes': 'Deportes', 'ciencia': 'Ciencia',
  'amistad': 'Amistad', 'idiomas': 'Idiomas', 'otros': 'Otros',
};

const retroLanguageLabels = {
  'es': 'Español', 'en': 'English', 'fr': 'Français', 'it': 'Italiano', 'pt': 'Português', 'de': 'Deutsch', 'ar': 'العربية',
  'ca': 'Català', 'eu': 'Euskara', 'gl': 'Galego', 'intl': 'Internacional',
};

const retroNickColors = ['#00E5FF', '#FF4FD8', '#FFE14F', '#7CFF4F', '#FF8A3D', '#B388FF', '#4FC3FF', '#FF5252', '#69F0AE', '#FFFFFF'];

const retroEmoticons = [':)', ':(', ';)', ':D', ':P', 'xD', ':O', ':*', '<3', '^_^', 'o_O', ':-/', 'B-)', '¬¬', '\\o/', '(y)'];
