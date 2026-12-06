import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../widgets/voice_note.dart';
import 'auth_service.dart';
import 'kivora_service.dart';
import 'storage_upload.dart';

class DirectMessage {
  final String id;
  final String branchId;
  final String senderId;
  final String recipientId;
  final String body;
  final DateTime? readAt;
  final DateTime createdAt;
  final String? attachmentPath;
  final String? attachmentName;
  final String? attachmentMime;
  final int? attachmentSize;
  final int? voiceDurationMs;
  final bool deletedForEveryone;

  const DirectMessage({
    required this.id,
    required this.branchId,
    required this.senderId,
    required this.recipientId,
    required this.body,
    this.readAt,
    required this.createdAt,
    this.attachmentPath,
    this.attachmentName,
    this.attachmentMime,
    this.attachmentSize,
    this.voiceDurationMs,
    this.deletedForEveryone = false,
  });

  bool get hasAttachment => attachmentPath != null;
  bool get isVoice =>
      hasAttachment &&
      (voiceDurationMs != null ||
          ((attachmentMime ?? '').startsWith('audio/') && (attachmentName ?? '').startsWith('voice-note')));

  static const baseColumns = 'id, branch_id, sender_id, recipient_id, body, read_at, created_at';

  /// Columns added by migration 00019 (files, voice notes, delete for everyone).
  static const fullColumns = '$baseColumns, attachment_path, attachment_name, attachment_mime, attachment_size, '
      'voice_duration_ms, deleted_for_everyone';

  factory DirectMessage.fromRow(Map<String, dynamic> r) => DirectMessage(
        id: r['id'] as String,
        branchId: r['branch_id'] as String,
        senderId: r['sender_id'] as String,
        recipientId: r['recipient_id'] as String,
        body: r['body'] as String? ?? '',
        readAt: DateTime.tryParse(r['read_at']?.toString() ?? '')?.toLocal(),
        createdAt: DateTime.tryParse(r['created_at']?.toString() ?? '')?.toLocal() ?? DateTime.now(),
        attachmentPath: r['attachment_path'] as String?,
        attachmentName: r['attachment_name'] as String?,
        attachmentMime: r['attachment_mime'] as String?,
        attachmentSize: (r['attachment_size'] as num?)?.toInt(),
        voiceDurationMs: (r['voice_duration_ms'] as num?)?.toInt(),
        deletedForEveryone: r['deleted_for_everyone'] as bool? ?? false,
      );

  DirectMessage copyWith({DateTime? readAt, bool? deleted}) => DirectMessage(
        id: id,
        branchId: branchId,
        senderId: senderId,
        recipientId: recipientId,
        body: deleted == true ? '' : body,
        readAt: readAt ?? this.readAt,
        createdAt: createdAt,
        attachmentPath: deleted == true ? null : attachmentPath,
        attachmentName: deleted == true ? null : attachmentName,
        attachmentMime: deleted == true ? null : attachmentMime,
        attachmentSize: deleted == true ? null : attachmentSize,
        voiceDurationMs: deleted == true ? null : voiceDurationMs,
        deletedForEveryone: deleted ?? deletedForEveryone,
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

  /// Keeps demo message ids unique when two are sent within one clock tick.
  int _demoSeq = 0;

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
  static final Set<String> _memoryHidden = {};

  /// Whether the database has migration 00019 (voice notes, files and
  /// deleting personal messages). Until then messages stay text only.
  bool _hasExtras = true;
  bool get supportsExtras => !_live || _hasExtras;

  /// Upload progress (0..1) of the voice note being sent, or null.
  double? uploadProgress;

  /// Fired when a message in one of my conversations changes (deleted for everyone).
  final _changed = StreamController<DirectMessage>.broadcast();
  Stream<DirectMessage> get changed => _changed.stream;

  Future<T> _withCols<T>(Future<T> Function(String cols) q) async {
    if (!_hasExtras) return q(DirectMessage.baseColumns);
    try {
      return await q(DirectMessage.fullColumns);
    } on PostgrestException catch (e) {
      if (e.code != '42703' && e.code != 'PGRST204') rethrow;
      _hasExtras = false;
      notifyListeners();
      return q(DirectMessage.baseColumns);
    }
  }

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
          .where((m) => !_memoryHidden.contains(m.id))
          .toList();
    }
    final rows = await _withCols((cols) => _db
        .from('direct_messages')
        .select(cols)
        .eq('branch_id', branchId)
        .or('and(sender_id.eq.$_me,recipient_id.eq.$otherUserId),and(sender_id.eq.$otherUserId,recipient_id.eq.$_me)')
        .order('created_at', ascending: true)
        .limit(500));
    var hidden = <String>{};
    if (_hasExtras) {
      try {
        final h = await _db.from('direct_message_hidden').select('message_id').eq('user_id', _me);
        hidden = {for (final r in h) r['message_id'] as String};
      } catch (e) {
        debugPrint('[Kivora] hidden messages unavailable: $e');
      }
    }
    return rows.map(DirectMessage.fromRow).where((m) => !hidden.contains(m.id)).toList();
  }

  /// Marks everything [otherUserId] sent me as read.
  Future<void> markRead(String otherUserId) async {
    final branchId = _branchId;
    if (branchId == null) return;
    if (!_live) {
      for (var i = 0; i < _memory.length; i++) {
        final m = _memory[i];
        if (m.senderId == otherUserId && m.recipientId == _me && m.readAt == null) {
          _memory[i] = m.copyWith(readAt: DateTime.now());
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

  /// Sends a text message, or a voice note when [voice] is given. Voice notes
  /// are uploaded to private storage only the two people can read.
  Future<DirectMessage> send(String otherUserId, String body, {VoiceRecording? voice}) async {
    final branchId = _branchId;
    if (branchId == null) throw StateError('Join a branch first.');
    final text = body.trim();
    if (text.isEmpty && voice == null) throw StateError('Type a message first.');
    if (text.length > 4000) throw StateError('Messages can be up to 4000 characters.');
    if (voice != null && !supportsExtras) {
      throw StateError('Voice notes in personal messages need the latest Kivora database update.');
    }
    String? path;
    if (voice != null) {
      if (voice.bytes.length > 25 * 1024 * 1024) throw StateError('Voice notes must be 25 MB or smaller.');
      path = '$branchId/$_me/$otherUserId/${DateTime.now().millisecondsSinceEpoch}-${voice.fileName}';
    }
    if (!_live) {
      final m = DirectMessage(
          id: 'dm-${DateTime.now().microsecondsSinceEpoch}-${++_demoSeq}',
          branchId: branchId,
          senderId: _me,
          recipientId: otherUserId,
          body: text,
          createdAt: DateTime.now(),
          attachmentPath: path,
          attachmentName: voice?.fileName,
          attachmentMime: voice?.mime,
          attachmentSize: voice?.bytes.length,
          voiceDurationMs: voice?.durationMs);
      _memory.add(m);
      unawaited(loadConversations());
      return m;
    }
    if (voice != null) {
      await uploadWithProgress(_db, bucket: 'dm-attachments', path: path!, bytes: voice.bytes, mime: voice.mime,
          onProgress: (p) {
        uploadProgress = p;
        notifyListeners();
      });
    }
    try {
      final row = await _withCols((cols) => _db
          .from('direct_messages')
          .insert({
            'branch_id': branchId,
            'sender_id': _me,
            'recipient_id': otherUserId,
            'body': text,
            if (voice != null) ...{
              'attachment_path': path,
              'attachment_name': voice.fileName,
              'attachment_mime': voice.mime,
              'attachment_size': voice.bytes.length,
              'voice_duration_ms': voice.durationMs,
            },
          })
          .select(cols)
          .single());
      unawaited(loadConversations().catchError((_) {}));
      return DirectMessage.fromRow(row);
    } on PostgrestException catch (e) {
      if (path != null) {
        try {
          await _db.storage.from('dm-attachments').remove([path]);
        } catch (_) {}
      }
      debugPrint('[Kivora] dm send failed: ${e.code} ${e.message}');
      if (e.code == '42501') {
        throw StateError('Personal messages are between members and branch admins only.');
      }
      throw StateError('Could not send the message. Please try again.');
    }
  }

  /// Deletes a message for me only, or for both people ([forEveryone]: the
  /// sender, or a branch admin in the conversation). The database checks who
  /// may do this.
  Future<void> delete(DirectMessage m, {required bool forEveryone}) async {
    if (!_live) {
      if (forEveryone) {
        final i = _memory.indexWhere((x) => x.id == m.id);
        if (i >= 0) _memory[i] = _memory[i].copyWith(deleted: true);
      } else {
        _memoryHidden.add(m.id);
      }
      return;
    }
    if (!_hasExtras) throw StateError('Deleting personal messages needs the latest Kivora database update.');
    try {
      final oldPath =
          await _db.rpc('delete_direct_message', params: {'p_message_id': m.id, 'p_for_everyone': forEveryone});
      if (oldPath is String && oldPath.isNotEmpty) {
        try {
          await _db.storage.from('dm-attachments').remove([oldPath]);
        } catch (e) {
          debugPrint('[Kivora] dm attachment cleanup failed: $e');
        }
      }
      unawaited(loadConversations().catchError((_) {}));
    } on PostgrestException catch (e) {
      debugPrint('[Kivora] dm delete failed: ${e.code} ${e.message}');
      if (e.code == '42501') throw StateError('You cannot delete this message for everyone.');
      if (e.code == 'PGRST202' || e.code == '42883') {
        _hasExtras = false;
        throw StateError('Deleting personal messages needs the latest Kivora database update.');
      }
      throw StateError('Could not delete the message.');
    }
  }

  final Map<String, (DateTime, Future<String?>)> _audioUrls = {};

  /// A short-lived link to a voice note (only the two people can get one).
  Future<String?> audioUrl(DirectMessage m) {
    final path = m.attachmentPath;
    if (!_live || path == null) return Future.value(null);
    final cached = _audioUrls[path];
    if (cached != null && DateTime.now().isBefore(cached.$1)) return cached.$2;
    final future =
        _db.storage.from('dm-attachments').createSignedUrl(path, 3600).then<String?>((u) => u).catchError((Object _) {
      _audioUrls.remove(path);
      return null;
    });
    _audioUrls[path] = (DateTime.now().add(const Duration(minutes: 50)), future);
    return future;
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
        // Deleted for everyone, by the other person or an admin.
        .onPostgresChanges(
          event: PostgresChangeEvent.update,
          schema: 'public',
          table: 'direct_messages',
          filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'recipient_id', value: me),
          callback: (p) => _onUpdate(p.newRecord),
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.update,
          schema: 'public',
          table: 'direct_messages',
          filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'sender_id', value: me),
          callback: (p) => _onUpdate(p.newRecord),
        )
        .subscribe();
  }

  void _onUpdate(Map<String, dynamic> row) {
    try {
      _changed.add(DirectMessage.fromRow(row));
    } catch (_) {}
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
    _memoryHidden.clear();
    _hasExtras = true;
    uploadProgress = null;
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
