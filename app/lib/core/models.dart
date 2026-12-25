import 'package:material_ui/material_ui.dart' show Color;

Color parseHex(String? hex, [Color fallback = const Color(0xFF8B5CF6)]) {
  if (hex == null || !RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(hex)) return fallback;
  return Color(int.parse('FF${hex.substring(1)}', radix: 16));
}

DateTime? parseDate(dynamic v) => v == null ? null : DateTime.tryParse(v.toString())?.toLocal();

class Me {
  final String id, kivoraId, email, displayName, bio, avatarColor;
  final bool isPublic, isAdmin, isAdult, ageVerified, notifyPreviews, phoneVerified, phoneDiscoverable;
  final String preferredLanguage;
  final String? phone;
  Me.fromJson(Map<String, dynamic> j)
      : id = j['id'],
        kivoraId = j['kivoraId'],
        email = j['email'],
        displayName = j['displayName'],
        bio = j['bio'] ?? '',
        avatarColor = j['avatarColor'] ?? '#8B5CF6',
        isPublic = j['isPublic'] ?? true,
        isAdmin = j['isAdmin'] ?? false,
        isAdult = j['isAdult'] ?? false,
        ageVerified = j['ageVerified'] ?? false,
        notifyPreviews = j['notifyPreviews'] ?? false,
        preferredLanguage = j['preferredLanguage'] ?? 'es',
        phone = j['phone'],
        phoneVerified = j['phoneVerified'] ?? false,
        phoneDiscoverable = j['phoneDiscoverable'] ?? true;
}

class PublicUser {
  final String id, kivoraId, displayName, bio, avatarColor;
  final String? alias, role;
  final bool mutual;
  final List<String> interests;
  PublicUser.fromJson(Map<String, dynamic> j)
      : id = j['id'],
        kivoraId = j['kivoraId'],
        displayName = j['displayName'],
        bio = j['bio'] ?? '',
        avatarColor = j['avatarColor'] ?? '#8B5CF6',
        alias = j['alias'],
        role = j['role'],
        mutual = j['mutual'] ?? false,
        interests = ((j['interests'] as List?) ?? []).map((e) => e.toString()).toList();
  String get shownName => (alias != null && alias!.isNotEmpty) ? alias! : displayName;
}

class ReplyRef {
  final String id;
  final String? senderId;
  final String body, kind;
  ReplyRef(this.id, this.senderId, this.body, [this.kind = 'text']);
}

/// Adjunto de un mensaje. Se descarga con el token desde [url].
class FileRef {
  final String id, kind, mime, name, url;
  final int size;
  final int? durationMs, width, height;
  FileRef.fromJson(Map<String, dynamic> j)
      : id = j['id'],
        kind = j['kind'] ?? 'file',
        mime = j['mime'] ?? 'application/octet-stream',
        name = j['name'] ?? 'archivo',
        url = j['url'] ?? '/v1/files/${j['id']}',
        size = (j['size'] as num?)?.toInt() ?? 0,
        durationMs = (j['durationMs'] as num?)?.toInt(),
        width = (j['width'] as num?)?.toInt(),
        height = (j['height'] as num?)?.toInt();

  String get sizeLabel {
    if (size < 1024) return '$size B';
    if (size < 1024 * 1024) return '${(size / 1024).toStringAsFixed(0)} KB';
    return '${(size / 1024 / 1024).toStringAsFixed(1)} MB';
  }
}

String durationLabel(int ms) {
  final s = (ms / 1000).round();
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}

/// Texto corto para listas y citas.
String messagePreview(String kind, String body, {bool deleted = false}) {
  if (deleted) return 'Mensaje eliminado';
  switch (kind) {
    case 'image':
      return body.isEmpty ? '📷 Foto' : '📷 $body';
    case 'video':
      return body.isEmpty ? '🎬 Vídeo' : '🎬 $body';
    case 'audio':
      return '🎤 Nota de voz';
    case 'file':
      return body.isEmpty ? '📎 Archivo' : '📎 $body';
    case 'call':
      return '📞 $body';
    default:
      return body;
  }
}

class ChatMessage {
  final String id, conversationId, kind;
  final String? senderId;
  String body;
  bool deleted;
  final ReplyRef? replyTo;
  final FileRef? file;
  final Map<String, dynamic>? meta;
  final DateTime createdAt;
  DateTime? editedAt;
  ChatMessage.fromJson(Map<String, dynamic> j)
      : id = j['id'].toString(),
        conversationId = j['conversationId'],
        senderId = j['senderId'],
        kind = j['kind'] ?? 'text',
        body = j['body'] ?? '',
        deleted = j['deleted'] ?? false,
        replyTo = j['replyTo'] == null
            ? null
            : ReplyRef(j['replyTo']['id'].toString(), j['replyTo']['senderId'], j['replyTo']['body'] ?? '', j['replyTo']['kind'] ?? 'text'),
        file = j['file'] == null ? null : FileRef.fromJson(j['file']),
        meta = j['meta'] is Map ? Map<String, dynamic>.from(j['meta']) : null,
        createdAt = parseDate(j['createdAt']) ?? DateTime.now(),
        editedAt = parseDate(j['editedAt']);
}

class LastMessage {
  final String? senderId;
  final String body, kind;
  final bool deleted;
  final DateTime createdAt;
  LastMessage.fromJson(Map<String, dynamic> j)
      : senderId = j['senderId'],
        body = j['body'] ?? '',
        kind = j['kind'] ?? 'text',
        deleted = j['deleted'] ?? false,
        createdAt = parseDate(j['createdAt']) ?? DateTime.now();
}

class Conversation {
  final String id, kind, myRole, description;
  final String? title;
  final List<PublicUser> members;
  final LastMessage? lastMessage;
  final int unread;
  final DateTime lastMessageAt;
  Conversation.fromJson(Map<String, dynamic> j)
      : id = j['id'],
        kind = j['kind'],
        title = j['title'],
        description = j['description'] ?? '',
        myRole = j['myRole'] ?? 'member',
        members = ((j['members'] as List?) ?? []).map((e) => PublicUser.fromJson(e)).toList(),
        lastMessage = j['lastMessage'] == null ? null : LastMessage.fromJson(j['lastMessage']),
        unread = j['unread'] ?? 0,
        lastMessageAt = parseDate(j['lastMessageAt']) ?? DateTime.now();

  bool get isGroup => kind == 'group';
  bool get isAdmin => myRole == 'owner' || myRole == 'admin';

  PublicUser? other(String myId) => isGroup ? null : members.where((m) => m.id != myId).firstOrNull;

  String displayTitle(String myId) => isGroup ? (title ?? 'Grupo') : (other(myId)?.displayName ?? 'Chat');
  String avatarColor(String myId) => isGroup ? '#14B8A6' : (other(myId)?.avatarColor ?? '#8B5CF6');
}

class RetroRoom {
  final String id, slug, name, description, category, language, rules;
  final bool isOfficial, isPrivate, hasPassword, isMod, isOwner;
  final int capacity, online;
  final String? inviteCode;
  final DateTime? expiresAt;
  RetroRoom.fromJson(Map<String, dynamic> j)
      : id = j['id'],
        slug = j['slug'] ?? '',
        name = j['name'],
        description = j['description'] ?? '',
        category = j['category'] ?? 'general',
        language = j['language'] ?? 'es',
        rules = j['rules'] ?? '',
        isOfficial = j['isOfficial'] ?? false,
        isPrivate = j['isPrivate'] ?? false,
        hasPassword = j['hasPassword'] ?? false,
        isMod = j['isMod'] ?? false,
        isOwner = j['isOwner'] ?? false,
        capacity = j['capacity'] ?? 100,
        online = j['online'] ?? 0,
        inviteCode = j['inviteCode'],
        expiresAt = parseDate(j['expiresAt']);
}

class RetroUser {
  final String uid, nick, color;
  bool isMod;
  RetroUser.fromJson(Map<String, dynamic> j)
      : uid = j['uid'] ?? '',
        nick = j['nick'] ?? '?',
        color = j['color'] ?? '#FFFFFF',
        isMod = j['isMod'] ?? false;
}

class RetroMessage {
  final String id, nick, color, body, kind;
  final String? uid;
  final String? replyNick, replyBody;
  final DateTime createdAt;
  RetroMessage.fromJson(Map<String, dynamic> j)
      : id = j['id'].toString(),
        uid = j['uid'],
        nick = j['nick'] ?? '',
        color = j['color'] ?? '#FFFFFF',
        body = j['body'] ?? '',
        kind = j['kind'] ?? 'text',
        replyNick = j['replyTo']?['nick'],
        replyBody = j['replyTo']?['body'],
        createdAt = parseDate(j['createdAt']) ?? DateTime.now();

  /// Línea local (entradas/salidas, avisos) que no viene del servidor.
  RetroMessage.local(this.body, {this.kind = 'event', this.color = '#7CFF4F'})
      : id = 'local-${DateTime.now().microsecondsSinceEpoch}',
        uid = null,
        nick = '',
        replyNick = null,
        replyBody = null,
        createdAt = DateTime.now();
}
