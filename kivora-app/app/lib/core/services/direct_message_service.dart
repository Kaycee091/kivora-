import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'auth_service.dart';
import 'kivora_service.dart';

class DirectMessage {
  final String id;
  final String branchId;
  final String senderId;
  final String recipientId;
  final String body;
  final DateTime? readAt;
  final DateTime createdAt;

  const DirectMessage({
    required this.id,
    required this.branchId,
    required this.senderId,
    required this.recipientId,
    required this.body,
    this.readAt,
    required this.createdAt,
  });

  factory DirectMessage.fromRow(Map<String, dynamic> r) => DirectMessage(
        id: r['id'] as String,
        branchId: r['branch_id'] as String,
        senderId: r['sender_id'] as String,
        recipientId: r['recipient_id'] as String,
        body: r['body'] as String? ?? '',
        readAt: DateTime.tryParse(r['read_at']?.toString() ?? '')?.toLocal(),
        createdAt: DateTime.tryParse(r['created_at']?.toString() ?? '')?.toLocal() ?? DateTime.now(),
      );
}

class Conversation {
  final String otherUserId;
  final String name;
  final String? avatarUrl;
  final bool isAdmin;
  final String lastBody;
  final DateTime lastAt;
  final bool lastFromMe;
  final int unread;

  const Conversation({
    required this.otherUserId,
    required this.name,
    this.avatarUrl,
    this.isAdmin = false,
    required this.lastBody,
    required this.lastAt,
    this.lastFromMe = false,
    this.unread = 0,
  });

  factory Conversation.fromRow(Map<String, dynamic> r) => Conversation(
        otherUserId: r['other_user_id'] as String,
        name: (r['full_name'] as String?)?.trim().isNotEmpty == true ? r['full_name'] as String : 'Member',
        avatarUrl: r['avatar_url'] as String?,
        isAdmin: r['is_admin'] as bool? ?? false,
        lastBody: r['last_body'] as String? ?? '',
        lastAt: DateTime.tryParse(r['last_at']?.toString() ?? '')?.toLocal() ?? DateTime.now(),
        lastFromMe: r['last_from_me'] as bool? ?? false,
        unread: (r['unread'] as num?)?.toInt() ?? 0,
      );
}

class MessageContact {
  final String userId;
  final String name;
  final String? avatarUrl;
  final bool isAdmin;
  const MessageContact({required this.userId, required this.name, this.avatarUrl, this.isAdmin = false});
}

/// Personal messages between a member and a branch admin. History is kept;
/// only the recipient can mark a message read (enforced in the database).
class DirectMessageService extends ChangeNotifier {
  static final DirectMessageService _instance = DirectMessageService._();
  factory DirectMessageService() => _instance;
  DirectMessageService._();

  List<Conversation> _conversations = const [];
  RealtimeChannel? _channel;
  String? _subscribedFor;

  List<Conversation> get conversations => _conversations;
  int get unreadTotal => _conversations.fold(0, (n, c) => n + c.unread);

  bool get _live => AuthService().isLiveMode && AuthService().checkSupabaseReady();
  SupabaseClient get _db => Supabase.instance.client;
  String get _me => AuthService().currentUserId ?? 'me';

  // In-memory store used only without a database (widget tests).
  static final List<DirectMessage> _memory = [];

  /// Fired for every message I receive while subscribed.
  final _incoming = StreamController<DirectMessage>.broadcast();
  Stream<DirectMessage> get incoming => _incoming.stream;

  String? get _branchId => KivoraService().currentBranchId;

  Future<void> loadConversations() async {
    final branchId = _branchId;
    if (branchId == null) return;
    _ensureSubscribed();
    if (!_live) {
      final byOther = <String, List<DirectMessage>>{};
      for (final m in _memory.where((m) => m.branchId == branchId && (m.senderId == _me || m.recipientId == _me))) {
        byOther.putIfAbsent(m.senderId == _me ? m.recipientId : m.senderId, () => []).add(m);
      }
      _conversations = [
        for (final e in byOther.entries)
          Conversation(
            otherUserId: e.key,
            name: KivoraService().members.where((m) => m.memberId == e.key).firstOrNull?.name ?? 'Member',
            lastBody: e.value.last.body,
            lastAt: e.value.last.createdAt,
            lastFromMe: e.value.last.senderId == _me,
            unread: e.value.where((m) => m.recipientId == _me && m.readAt == null).length,
          )
      ]..sort((a, b) => b.lastAt.compareTo(a.lastAt));
      notifyListeners();
      return;
    }
    try {
      final rows = await _db.rpc('my_conversations', params: {'p_branch_id': branchId});
      _conversations = [for (final r in rows as List) Conversation.fromRow(Map<String, dynamic>.from(r as Map))];
      notifyListeners();
    } on PostgrestException catch (e) {
      debugPrint('[Kivora] conversations failed: ${e.code} ${e.message}');
      throw StateError('Could not load your messages.');
    }
  }

  Future<List<MessageContact>> contacts() async {
    final branchId = _branchId;
    if (branchId == null) return const [];
    if (!_live) {
      return KivoraService()
          .members
          .where((m) => m.branchId == branchId && m.memberId != _me)
          .map((m) => MessageContact(userId: m.memberId, name: m.name))
          .toList();
    }
    try {
      final rows = await _db.rpc('message_contacts', params: {'p_branch_id': branchId});
      return [
        for (final r in rows as List)
          MessageContact(
            userId: r['user_id'] as String,
            name: (r['full_name'] as String?)?.trim().isNotEmpty == true ? r['full_name'] as String : 'Member',
            avatarUrl: r['avatar_url'] as String?,
            isAdmin: r['is_admin'] as bool? ?? false,
          )
      ];
    } on PostgrestException catch (e) {
      debugPrint('[Kivora] contacts failed: ${e.code} ${e.message}');
      throw StateError('Could not load who you can message.');
    }
  }

  /// The whole conversation with [otherUserId] (oldest first).
  Future<List<DirectMessage>> thread(String otherUserId) async {
    final branchId = _branchId;
    if (branchId == null) return const [];
    if (!_live) {
      return _memory
          .where((m) =>
              m.branchId == branchId &&
              ((m.senderId == _me && m.recipientId == otherUserId) ||
                  (m.senderId == otherUserId && m.recipientId == _me)))
          .toList();
    }
    final rows = await _db
        .from('direct_messages')
        .select('id, branch_id, sender_id, recipient_id, body, read_at, created_at')
        .eq('branch_id', branchId)
        .or('and(sender_id.eq.$_me,recipient_id.eq.$otherUserId),and(sender_id.eq.$otherUserId,recipient_id.eq.$_me)')
        .order('created_at', ascending: true)
        .limit(500);
    return rows.map(DirectMessage.fromRow).toList();
  }

  /// Marks everything [otherUserId] sent me as read.
  Future<void> markRead(String otherUserId) async {
    final branchId = _branchId;
    if (branchId == null) return;
    if (!_live) {
      for (var i = 0; i < _memory.length; i++) {
        final m = _memory[i];
        if (m.senderId == otherUserId && m.recipientId == _me && m.readAt == null) {
          _memory[i] = DirectMessage(
              id: m.id,
              branchId: m.branchId,
              senderId: m.senderId,
              recipientId: m.recipientId,
              body: m.body,
              readAt: DateTime.now(),
              createdAt: m.createdAt);
        }
      }
    } else {
      try {
        await _db
            .from('direct_messages')
            .update({'read_at': DateTime.now().toUtc().toIso8601String()})
            .eq('branch_id', branchId)
            .eq('sender_id', otherUserId)
            .eq('recipient_id', _me)
            .isFilter('read_at', null);
      } catch (e) {
        debugPrint('[Kivora] mark read failed: $e');
      }
    }
    _conversations = [
      for (final c in _conversations)
        c.otherUserId == otherUserId
            ? Conversation(
                otherUserId: c.otherUserId,
                name: c.name,
                avatarUrl: c.avatarUrl,
                isAdmin: c.isAdmin,
                lastBody: c.lastBody,
                lastAt: c.lastAt,
                lastFromMe: c.lastFromMe)
            : c
    ];
    notifyListeners();
  }

  Future<DirectMessage> send(String otherUserId, String body) async {
    final branchId = _branchId;
    if (branchId == null) throw StateError('Join a branch first.');
    final text = body.trim();
    if (text.isEmpty) throw StateError('Type a message first.');
    if (text.length > 4000) throw StateError('Messages can be up to 4000 characters.');
    if (!_live) {
      final m = DirectMessage(
          id: 'dm-${DateTime.now().microsecondsSinceEpoch}',
          branchId: branchId,
          senderId: _me,
          recipientId: otherUserId,
          body: text,
          createdAt: DateTime.now());
      _memory.add(m);
      unawaited(loadConversations());
      return m;
    }
    try {
      final row = await _db
          .from('direct_messages')
          .insert({'branch_id': branchId, 'sender_id': _me, 'recipient_id': otherUserId, 'body': text})
          .select('id, branch_id, sender_id, recipient_id, body, read_at, created_at')
          .single();
      unawaited(loadConversations().catchError((_) {}));
      return DirectMessage.fromRow(row);
    } on PostgrestException catch (e) {
      debugPrint('[Kivora] dm send failed: ${e.code} ${e.message}');
      if (e.code == '42501') {
        throw StateError('Personal messages are between members and branch admins only.');
      }
      throw StateError('Could not send the message. Please try again.');
    }
  }

  void _ensureSubscribed() {
    if (!_live) return;
    final me = AuthService().currentUserId;
    if (me == null || _subscribedFor == me) return;
    final old = _channel;
    if (old != null) unawaited(_db.removeChannel(old));
    _subscribedFor = me;
    _channel = _db
        .channel('dm-inbox-$me')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'direct_messages',
          filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'recipient_id', value: me),
          callback: (p) {
            try {
              final m = DirectMessage.fromRow(p.newRecord);
              _incoming.add(m);
            } catch (_) {}
            unawaited(loadConversations().catchError((_) {}));
          },
        )
        .subscribe();
  }

  /// Forgets the signed-in user's conversations (sign-out / account switch).
  Future<void> clearForSignOut() async {
    final ch = _channel;
    _channel = null;
    _subscribedFor = null;
    _conversations = const [];
    if (ch != null && _live) {
      try {
        await _db.removeChannel(ch);
      } catch (_) {}
    }
    notifyListeners();
  }

  @visibleForTesting
  void resetForTests() {
    _memory.clear();
    _conversations = const [];
  }

  /// Test hook: a message arriving from someone else.
  @visibleForTesting
  void receiveForTests(DirectMessage m) {
    _memory.add(m);
    _incoming.add(m);
    unawaited(loadConversations());
  }
}
