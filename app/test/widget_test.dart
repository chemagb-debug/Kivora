import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kivora/core/api.dart';
import 'package:kivora/core/models.dart';
import 'package:kivora/core/theme.dart';
import 'package:kivora/screens/retro/retro_ui.dart';
import 'package:kivora/screens/roadmap_screen.dart';
import 'package:kivora/ui/widgets.dart';

void main() {
  group('modelos', () {
    test('parsea conversaciones y calcula el título del chat directo', () {
      final c = Conversation.fromJson({
        'id': 'c1', 'kind': 'direct', 'title': null, 'myRole': 'member', 'unread': 2,
        'members': [
          {'id': 'me', 'kivoraId': 'yo', 'displayName': 'Yo', 'role': 'member'},
          {'id': 'u2', 'kivoraId': 'ana', 'displayName': 'Ana López', 'avatarColor': '#EC4899', 'role': 'member'},
        ],
        'lastMessage': {'id': '5', 'senderId': 'u2', 'kind': 'text', 'body': 'hola', 'deleted': false, 'createdAt': '2026-12-19T10:00:00Z'},
        'lastMessageAt': '2026-12-19T10:00:00Z',
      });
      expect(c.displayTitle('me'), 'Ana López');
      expect(c.avatarColor('me'), '#EC4899');
      expect(c.unread, 2);
      expect(c.lastMessage!.body, 'hola');
    });

    test('parsea mensajes con respuesta y mensajes eliminados', () {
      final m = ChatMessage.fromJson({
        'id': '10', 'conversationId': 'c1', 'senderId': 'u2', 'kind': 'text', 'body': '', 'deleted': true,
        'replyTo': {'id': '9', 'senderId': 'me', 'body': 'original'}, 'createdAt': '2026-12-19T10:00:00Z', 'editedAt': null,
      });
      expect(m.deleted, isTrue);
      expect(m.replyTo!.body, 'original');
    });

    test('parsea mensajes RETRO y colores', () {
      final m = RetroMessage.fromJson({'id': 3, 'uid': 'abc', 'nick': 'Neo', 'color': '#00E5FF', 'body': 'hola', 'kind': 'action', 'replyTo': {'id': 2, 'nick': 'Trinity', 'body': 'ey'}, 'createdAt': '2026-12-19T10:00:00Z'});
      expect(m.id, '3');
      expect(m.replyNick, 'Trinity');
      expect(parseHex('#00E5FF'), const Color(0xFF00E5FF));
      expect(parseHex('nope', K.purple), K.purple);
    });
  });

  test('URL de WebSocket derivada de la del servidor', () {
    expect(ApiClient('http://10.0.2.2:8080').wsUrl, 'ws://10.0.2.2:8080/ws');
    expect(ApiClient('https://api.kivora.app/').wsUrl, 'wss://api.kivora.app/ws');
  });

  testWidgets('la hoja de ruta distingue lo hecho de lo pendiente', (tester) async {
    await tester.pumpWidget(MaterialApp(theme: K.theme(), home: const RoadmapScreen(section: RoadmapSection.ai)));
    expect(find.text('KIVORA AI'), findsWidgets);
    expect(find.textContaining('NO está conectada'), findsOneWidget);
  });

  testWidgets('ventana RETRO y botones se renderizan', (tester) async {
    var pressed = false;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: RetroWindow(title: 'La Cafetería', child: RetroButton(label: 'Entrar', onPressed: () => pressed = true)),
      ),
    ));
    expect(find.text('La Cafetería'), findsOneWidget);
    await tester.tap(find.text('Entrar'));
    expect(pressed, isTrue);
  });

  testWidgets('avatar con iniciales', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: KAvatar(name: 'Ana López'))));
    expect(find.text('AL'), findsOneWidget);
  });
}
