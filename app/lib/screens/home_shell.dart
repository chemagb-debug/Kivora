import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../core/theme.dart';
import 'universe_hub.dart';
import 'private/private_home.dart';
import 'world/world_home.dart';
import 'retro/retro_home.dart';
import 'profile/profile_screen.dart';

/// Pestaña activa, accesible desde cualquier pantalla del shell.
class HomeTab extends ValueNotifier<int> {
  HomeTab() : super(0);
  void go(int i) => value = i;
}

class HomeShell extends StatelessWidget {
  const HomeShell({super.key});
  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(create: (_) => HomeTab(), child: const _Shell());
  }
}

class _Shell extends StatelessWidget {
  const _Shell();
  @override
  Widget build(BuildContext context) {
    final tab = context.watch<HomeTab>();
    final isRetro = tab.value == 3;
    return Scaffold(
      body: IndexedStack(index: tab.value, children: const [
        UniverseHub(),
        PrivateHome(),
        WorldHome(),
        RetroHome(),
        ProfileScreen(),
      ]),
      bottomNavigationBar: NavigationBarTheme(
        data: isRetro
            ? NavigationBarThemeData(
                backgroundColor: const Color(0xFFC0C0C0),
                indicatorColor: const Color(0xFF000080),
                labelTextStyle: WidgetStateProperty.all(const TextStyle(fontFamily: 'RetroMono', fontSize: 11, color: Colors.black, fontWeight: FontWeight.w700)),
                iconTheme: WidgetStateProperty.resolveWith((s) => IconThemeData(color: s.contains(WidgetState.selected) ? Colors.white : Colors.black)),
                height: 68,
              )
            : Theme.of(context).navigationBarTheme,
        child: NavigationBar(
          selectedIndex: tab.value,
          onDestinationSelected: tab.go,
          destinations: const [
            NavigationDestination(icon: Icon(Icons.blur_on_outlined), selectedIcon: Icon(Icons.blur_on, color: K.cyan), label: 'Universos'),
            NavigationDestination(icon: Icon(Icons.chat_bubble_outline), selectedIcon: Icon(Icons.chat_bubble, color: K.turquoise), label: 'Private'),
            NavigationDestination(icon: Icon(Icons.public_outlined), selectedIcon: Icon(Icons.public, color: K.pink), label: 'World'),
            NavigationDestination(icon: Icon(Icons.terminal_outlined), selectedIcon: Icon(Icons.terminal), label: 'Retro'),
            NavigationDestination(icon: Icon(Icons.person_outline), selectedIcon: Icon(Icons.person, color: K.violet), label: 'Perfil'),
          ],
        ),
      ),
    );
  }
}
