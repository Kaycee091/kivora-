import 'dart:async';
import 'dart:io' show File;
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import 'auth_service.dart';
import 'kivora_service.dart';

/// One branch chat message.
class ChatMessage {
  final String id;
  final String branchId;
  final String senderId;
  final String senderName;
  final String? senderAvatar;
  final String body;
  final String? attachmentPath;
  final String? attachmentName;
  final String? attachmentMime;
  final int? attachmentSize;
  final bool mentionAll;
  final List<String> mentions;
  final bool isPinned;
  final bool deletedForEveryone;
  final DateTime createdAt;

  const ChatMessage({
    required this.id,
    required this.branchId,
    required this.senderId,
    required this.senderName,
    this.senderAvatar,
    required this.body,
    this.attachmentPath,
    this.attachmentName,
    this.attachmentMime,
    this.attachmentSize,
    this.mentionAll = false,
    this.mentions = const [],
    this.isPinned = false,
    this.deletedForEveryone = false,
    required this.createdAt,
  });

  bool get hasAttachment => attachmentPath != null;
  bool get isImage => (attachmentMime ?? '').startsWith('image/');

  static const columns = 'id, branch_id, sender_id, body, attachment_path, attachment_name, attachment_mime, '
      'attachment_size, mention_all, mentions, is_pinned, deleted_for_everyone, created_at, '
      'sender:profiles!chat_messages_sender_id_fkey(full_name, avatar_url)';

  factory ChatMessage.fromRow(Map<String, dynamic> r) {
    final sender = r['sender'] is Map ? Map<String, dynamic>.from(r['sender'] as Map) : const <String, dynamic>{};
    return ChatMessage(
      id: r['id'] as String,
      branchId: r['branch_id'] as String,
      senderId: r['sender_id'] as String,
      senderName:
          (sender['full_name'] as String?)?.trim().isNotEmpty == true ? sender['full_name'] as String : 'Member',
      senderAvatar: sender['avatar_url'] as String?,
      body: r['body'] as String? ?? '',
      attachmentPath: r['attachment_path'] as String?,
      attachmentName: r['attachment_name'] as String?,
      attachmentMime: r['attachment_mime'] as String?,
      attachmentSize: (r['attachment_size'] as num?)?.toInt(),
      mentionAll: r['mention_all'] as bool? ?? false,
      mentions: [for (final m in (r['mentions'] as List? ?? const [])) m.toString()],
      isPinned: r['is_pinned'] as bool? ?? false,
      deletedForEveryone: r['deleted_for_everyone'] as bool? ?? false,
      createdAt: DateTime.tryParse(r['created_at']?.toString() ?? '')?.toLocal() ?? DateTime.now(),
    );
  }

  ChatMessage copyWith({String? senderName, String? senderAvatar, bool? isPinned, bool? deleted}) => ChatMessage(
        id: id,
        branchId: branchId,
        senderId: senderId,
        senderName: senderName ?? this.senderName,
        senderAvatar: senderAvatar ?? this.senderAvatar,
        body: deleted == true ? '' : body,
        attachmentPath: deleted == true ? null : attachmentPath,
        attachmentName: deleted == true ? null : attachmentName,
        attachmentMime: deleted == true ? null : attachmentMime,
        attachmentSize: deleted == true ? null : attachmentSize,
        mentionAll: deleted == true ? false : mentionAll,
        mentions: deleted == true ? const [] : mentions,
        isPinned: deleted == true ? false : (isPinned ?? this.isPinned),
        deletedForEveryone: deleted ?? deletedForEveryone,
        createdAt: createdAt,
      );
}

/// A file chosen for upload.
class ChatAttachment {
  final String name;
  final Uint8List bytes;
  const ChatAttachment(this.name, this.bytes);
}

/// Attachment rules shared by the picker and the upload.
class ChatFiles {
  ChatFiles._();
  static const maxBytes = 25 * 1024 * 1024;

  static const _mimes = {
    'jpg': 'image/jpeg',
    'jpeg': 'image/jpeg',
    'png': 'image/png',
    'gif': 'image/gif',
    'webp': 'image/webp',
    'heic': 'image/heic',
    'pdf': 'application/pdf',
    'txt': 'text/plain',
    'csv': 'text/csv',
    'doc': 'application/msword',
    'docx': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'xls': 'application/vnd.ms-excel',
    'xlsx': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'ppt': 'application/vnd.ms-powerpoint',
    'pptx': 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
    'zip': 'application/zip',
    'mp3': 'audio/mpeg',
    'm4a': 'audio/mp4',
    'mp4': 'video/mp4',
    'mov': 'video/quicktime',
  };

  static List<String> get allowedExtensions => _mimes.keys.toList();

  static String extensionOf(String name) {
    final i = name.lastIndexOf('.');
    return i < 0 ? '' : name.substring(i + 1).toLowerCase();
  }

  static String? mimeFor(String name) => _mimes[extensionOf(name)];

  /// Why this file cannot be sent, or null when it is fine.
  static String? problem(String name, int size) {
    if (size <= 0) return 'That file is empty.';
    if (size > maxBytes) return 'Files must be 25 MB or smaller.';
    if (mimeFor(name) == null) {
      return 'This file type is not allowed. Send images, PDFs, Office documents, text, ZIP, audio or video.';
    }
    return null;
  }

  /// A storage-safe version of the file name.
  static String safeName(String name) {
    final cleaned = name.replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '_');
    final trimmed = cleaned.length > 80 ? cleaned.substring(cleaned.length - 80) : cleaned;
    return trimmed.isEmpty ? 'file' : trimmed;
  }

  static String formatSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}

/// Branch chat for the current branch: realtime messages, attachments,
/// delete for me / for everyone, pins and admin mentions. Permissions are
/// enforced by RLS and the chat_* database functions.
class ChatService extends ChangeNotifier {
  static final ChatService _instance = ChatService._();
  factory ChatService() => _instance;
  ChatService._();

  String? _branchId;
  List<ChatMessage> _messages = [];
  bool _loading = false;
  String? _error;
  RealtimeChannel? _channel;

  /// False while the realtime connection is down (shown as "Reconnecting…").
  bool connected = true;
  bool _missedEvents = false;

  /// Upload progress (0..1) of the attachment being sent, or null.
  double? uploadProgress;

  List<ChatMessage> get messages => List.unmodifiable(_messages);
  List<ChatMessage> get pinned => _messages.where((m) => m.isPinned && !m.deletedForEveryone).toList();
  bool get loading => _loading;
  String? get error => _error;
  String? get branchId => _branchId;

  bool get _live => AuthService().isLiveMode && AuthService().checkSupabaseReady();
  SupabaseClient get _db => Supabase.instance.client;
  String get _me => AuthService().currentUserId ?? 'me';

  // In-memory store used only when there is no database (widget tests).
  static final Map<String, List<ChatMessage>> _memory = {};
  static final Set<String> _memoryHidden = {};

  Future<void> open(String branchId) async {
    if (_branchId == branchId && _messages.isNotEmpty) return;
    await close();
    _branchId = branchId;
    connected = true;
    _missedEvents = false;
    await refresh();
    _subscribe(branchId);
  }

  Future<void> close() async {
    final ch = _channel;
    _channel = null;
    if (ch != null && _live) {
      try {
        await _db.removeChannel(ch);
      } catch (_) {}
    }
    _branchId = null;
    _messages = [];
    _previews.clear();
  }

  Future<void> refresh() async {
    final branchId = _branchId;
    if (branchId == null) return;
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      if (!_live) {
        _messages = (_memory[branchId] ?? []).where((m) => !_memoryHidden.contains(m.id)).toList();
      } else {
        final rows = await _db
            .from('chat_messages')
            .select(ChatMessage.columns)
            .eq('branch_id', branchId)
            .order('created_at', ascending: false)
            .limit(200);
        final hidden = await _db.from('chat_message_hidden').select('message_id').eq('user_id', _me);
        final hiddenIds = {for (final h in hidden) h['message_id'] as String};
        _messages = rows.map(ChatMessage.fromRow).where((m) => !hiddenIds.contains(m.id)).toList().reversed.toList();
      }
    } catch (e) {
      debugPrint('[Kivora] chat load failed: $e');
      _error = 'Could not load the branch chat.';
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  void _subscribe(String branchId) {
    if (!_live) return;
    _channel = _db
        .channel('branch-chat-$branchId')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'chat_messages',
          filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'branch_id', value: branchId),
          callback: (p) => unawaited(_onRemote(p.newRecord['id'] as String?)),
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.update,
          schema: 'public',
          table: 'chat_messages',
          filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'branch_id', value: branchId),
          callback: (p) => unawaited(_onRemote(p.newRecord['id'] as String?)),
        )
        .subscribe((status, error) {
      if (_branchId != branchId) return;
      if (status == RealtimeSubscribeStatus.subscribed) {
        final wasDown = !connected || _missedEvents;
        connected = true;
        _missedEvents = false;
        // Messages sent while the connection was down are fetched again;
        // [_upsert] by id keeps the list free of duplicates.
        if (wasDown) unawaited(refresh());
        notifyListeners();
      } else {
        debugPrint('[Kivora] chat realtime $status ${error ?? ''}');
        connected = false;
        _missedEvents = true;
        notifyListeners();
      }
    });
  }

  /// Re-reads one message (with its sender) after a realtime event.
  Future<void> _onRemote(String? id) async {
    if (id == null || _branchId == null) return;
    try {
      final row = await _db.from('chat_messages').select(ChatMessage.columns).eq('id', id).maybeSingle();
      if (row == null) return;
      _upsert(ChatMessage.fromRow(row));
    } catch (e) {
      debugPrint('[Kivora] chat realtime fetch failed: $e');
    }
  }

  void _upsert(ChatMessage m) {
    if (m.branchId != _branchId) return;
    final i = _messages.indexWhere((x) => x.id == m.id);
    if (i >= 0) {
      _messages[i] = m;
    } else {
      _messages.add(m);
      _messages.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    }
    notifyListeners();
  }

  /// Sends a message. [mentions] / [mentionAll] are only accepted from admins
  /// (the database refuses them otherwise).
  Future<void> send({
    String body = '',
    ChatAttachment? attachment,
    List<String> mentions = const [],
    bool mentionAll = false,
  }) async {
    final branchId = _branchId;
    if (branchId == null) throw StateError('Open a branch chat first.');
    final text = body.trim();
    if (text.isEmpty && attachment == null) throw StateError('Type a message or attach a file.');
    if (text.length > 4000) throw StateError('Messages can be up to 4000 characters.');
    String? path;
    String? mime;
    if (attachment != null) {
      final problem = ChatFiles.problem(attachment.name, attachment.bytes.length);
      if (problem != null) throw StateError(problem);
      mime = ChatFiles.mimeFor(attachment.name);
      path = '$branchId/$_me/${DateTime.now().millisecondsSinceEpoch}-${ChatFiles.safeName(attachment.name)}';
    }

    if (!_live) {
      final m = ChatMessage(
        id: 'chat-${DateTime.now().microsecondsSinceEpoch}',
        branchId: branchId,
        senderId: _me,
        senderName: KivoraService().currentUserName.isEmpty ? 'You' : KivoraService().currentUserName,
        body: text,
        attachmentPath: path,
        attachmentName: attachment?.name,
        attachmentMime: mime,
        attachmentSize: attachment?.bytes.length,
        mentionAll: mentionAll,
        mentions: mentions,
        createdAt: DateTime.now(),
      );
      (_memory[branchId] ??= []).add(m);
      _upsert(m);
      return;
    }

    if (attachment != null) {
      await _uploadWithProgress(path!, attachment.bytes, mime!);
    }
    try {
      final row = await _db
          .from('chat_messages')
          .insert({
            'branch_id': branchId,
            'sender_id': _me,
            'body': text,
            if (path != null) ...{
              'attachment_path': path,
              'attachment_name': attachment!.name.length > 200 ? attachment.name.substring(0, 200) : attachment.name,
              'attachment_mime': mime,
              'attachment_size': attachment.bytes.length,
            },
            if (mentionAll) 'mention_all': true,
            if (mentions.isNotEmpty) 'mentions': mentions,
          })
          .select(ChatMessage.columns)
          .single();
      _upsert(ChatMessage.fromRow(row));
    } on PostgrestException catch (e) {
      if (path != null) {
        try {
          await _db.storage.from('chat-attachments').remove([path]);
        } catch (_) {}
      }
      debugPrint('[Kivora] chat send failed: ${e.code} ${e.message}');
      if (e.code == '42501') {
        throw StateError('You cannot send this message. The chat may be locked, or tagging is for admins only.');
      }
      throw StateError('Could not send the message. Please try again.');
    }
  }

  /// Streams the file to Supabase Storage so real upload progress can be shown.
  Future<void> _uploadWithProgress(String path, Uint8List bytes, String mime) async {
    final token = _db.auth.currentSession?.accessToken;
    if (token == null) throw StateError('Please sign in again.');
    final uri = Uri.parse('${_db.storage.url}/object/chat-attachments/$path');
    final req = http.StreamedRequest('POST', uri)
      ..headers.addAll({
        if (_db.storage.headers['apikey'] != null) 'apikey': _db.storage.headers['apikey']!,
        'Authorization': 'Bearer $token',
        'Content-Type': mime,
        'x-upsert': 'false',
        'cache-control': 'max-age=3600',
      })
      ..contentLength = bytes.length;
    uploadProgress = 0;
    notifyListeners();
    final client = http.Client();
    try {
      final responseFuture = client.send(req);
      const chunk = 64 * 1024;
      for (var offset = 0; offset < bytes.length; offset += chunk) {
        final end = offset + chunk > bytes.length ? bytes.length : offset + chunk;
        req.sink.add(bytes.sublist(offset, end));
        uploadProgress = end / bytes.length;
        notifyListeners();
        await Future<void>.delayed(Duration.zero);
      }
      await req.sink.close();
      final res = await responseFuture;
      final body = await res.stream.bytesToString();
      if (res.statusCode >= 300) {
        debugPrint('[Kivora] chat upload failed: ${res.statusCode} $body');
        if (res.statusCode == 413) throw StateError('Files must be 25 MB or smaller.');
        if (res.statusCode == 403 || res.statusCode == 401) {
          throw StateError('You cannot send files here right now (the chat may be locked).');
        }
        throw StateError('The file could not be uploaded. Please try again.');
      }
    } on StateError {
      rethrow;
    } catch (e) {
      debugPrint('[Kivora] chat upload error: $e');
      throw StateError('The file could not be uploaded. Check your connection and try again.');
    } finally {
      client.close();
      uploadProgress = null;
      notifyListeners();
    }
  }

  /// Hides a message for the signed-in user only.
  Future<void> deleteForMe(String messageId) async {
    if (!_live) {
      _memoryHidden.add(messageId);
    } else {
      try {
        await _db.from('chat_message_hidden').insert({'message_id': messageId, 'user_id': _me});
      } on PostgrestException catch (e) {
        // Already hidden (23505) is fine.
        if (e.code == '23505') {
          _messages.removeWhere((m) => m.id == messageId);
          notifyListeners();
          return;
        }
        debugPrint('[Kivora] chat hide failed: ${e.message}');
        throw StateError('Could not delete the message.');
      }
    }
    _messages.removeWhere((m) => m.id == messageId);
    notifyListeners();
  }

  /// Deletes a message for everyone (sender when allowed, or a moderator).
  Future<void> deleteForEveryone(String messageId) async {
    final i = _messages.indexWhere((m) => m.id == messageId);
    if (!_live) {
      if (i >= 0) {
        _messages[i] = _messages[i].copyWith(deleted: true);
        final list = _memory[_branchId] ?? [];
        final j = list.indexWhere((m) => m.id == messageId);
        if (j >= 0) list[j] = _messages[i];
      }
      notifyListeners();
      return;
    }
    try {
      final oldPath = await _db.rpc('chat_delete_for_everyone', params: {'p_message_id': messageId});
      if (oldPath is String && oldPath.isNotEmpty) {
        try {
          await _db.storage.from('chat-attachments').remove([oldPath]);
        } catch (e) {
          debugPrint('[Kivora] attachment cleanup failed: $e');
        }
      }
      if (i >= 0) _messages[i] = _messages[i].copyWith(deleted: true);
      notifyListeners();
    } on PostgrestException catch (e) {
      throw StateError(e.code == '42501' ? 'You cannot delete this message for everyone.' : 'Could not delete it.');
    }
  }

  Future<void> setPinned(String messageId, bool pinned) async {
    final i = _messages.indexWhere((m) => m.id == messageId);
    if (_live) {
      try {
        await _db.rpc('chat_set_pinned', params: {'p_message_id': messageId, 'p_pinned': pinned});
      } on PostgrestException catch (e) {
        throw StateError(e.code == '42501' ? 'Only branch admins can pin messages.' : 'Could not update the pin.');
      }
    }
    if (i >= 0) _messages[i] = _messages[i].copyWith(isPinned: pinned);
    notifyListeners();
  }

  /// Opens an attachment with the device's app chooser (a link in the browser).
  Future<void> openAttachment(ChatMessage m) async {
    final path = m.attachmentPath;
    if (path == null) return;
    if (!_live) throw StateError('Attachments need a connection to Kivora.');
    final String url;
    try {
      url = await _db.storage.from('chat-attachments').createSignedUrl(path, 300);
    } catch (e) {
      throw StateError('Could not open the file. You may no longer have access to it.');
    }
    if (kIsWeb) {
      if (!await launchUrl(Uri.parse(url), webOnlyWindowName: '_blank')) throw StateError('Could not open the file.');
      return;
    }
    final res = await http.get(Uri.parse(url));
    if (res.statusCode != 200) throw StateError('Could not download the file.');
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/${ChatFiles.safeName(m.attachmentName ?? 'file')}');
    await file.writeAsBytes(res.bodyBytes, flush: true);
    final result = await OpenFilex.open(file.path, type: m.attachmentMime);
    if (result.type != ResultType.done) {
      throw StateError(result.type == ResultType.noAppToOpen
          ? 'No app on this device can open this file.'
          : 'Could not open the file.');
    }
  }

  /// Signed URL for showing an image preview.
  /// Signed preview links, shared by every rebuild until shortly before they
  /// expire (one request per image instead of one per frame).
  final Map<String, (DateTime, Future<String?>)> _previews = {};

  Future<String?> previewUrl(ChatMessage m) {
    final path = m.attachmentPath;
    if (!_live || path == null || !m.isImage) return Future.value(null);
    final cached = _previews[path];
    if (cached != null && DateTime.now().isBefore(cached.$1)) return cached.$2;
    final future = _db.storage
        .from('chat-attachments')
        .createSignedUrl(path, 3600)
        .then<String?>((u) => u)
        .catchError((Object _) {
      _previews.remove(path); // try again on the next build
      return null;
    });
    _previews[path] = (DateTime.now().add(const Duration(minutes: 50)), future);
    return future;
  }

  @visibleForTesting
  void resetForTests() {
    _memory.clear();
    _memoryHidden.clear();
    _messages = [];
    _branchId = null;
    uploadProgress = null;
    connected = true;
    _missedEvents = false;
  }
}
