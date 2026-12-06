import 'package:cached_network_image/cached_network_image.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/l10n/strings.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/branch_profile_service.dart';
import '../../../core/services/chat_service.dart';
import '../../../core/services/directory_service.dart';
import '../../../core/services/kivora_service.dart';
import '../../../core/services/permission_service.dart';
import '../../../core/theme/kivora_theme.dart';
import '../../../core/widgets/kivora_states.dart';
import '../../../core/widgets/role_badges.dart';
import '../../../core/widgets/voice_note.dart';

/// Branch chat: everyone in the branch, realtime. Admins can lock the chat,
/// pin messages, tag everyone or one member, and delete any message.
class BranchChatScreen extends StatefulWidget {
  const BranchChatScreen({super.key});

  @override
  State<BranchChatScreen> createState() => _BranchChatScreenState();
}

class _BranchChatScreenState extends State<BranchChatScreen> {
  final _chat = ChatService();
  final _perms = PermissionService();
  final _text = TextEditingController();
  final _scroll = ScrollController();
  ChatAttachment? _attachment;
  bool _mentionAll = false;
  DirectoryMember? _mention;
  bool _sending = false;
  final _voice = VoiceRecorder();

  String? get _branchId => KivoraService().currentBranchId;
  String? get _me => AuthService().currentUserId;

  @override
  void initState() {
    super.initState();
    final id = _branchId;
    if (id != null) {
      _chat.open(id);
      _perms.refresh();
    }
    _chat.addListener(_scrollToEnd);
  }

  @override
  void dispose() {
    _chat.removeListener(_scrollToEnd);
    _voice.dispose();
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }

  bool get _canModerate => _perms.has(Perm.chatModerate);

  bool get _locked => BranchProfileService().current?.chatLocked ?? false;

  bool get _canSend => !_locked || _perms.has(Perm.chatSendWhenLocked);

  Future<void> _pickFile() async {
    final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ChatFiles.allowedExtensions,
      withData: true,
    );
    final f = result?.files.singleOrNull;
    if (f == null || !mounted) return;
    final bytes = f.bytes;
    if (bytes == null) {
      showKivoraSnack(context, 'Could not read that file.', error: true);
      return;
    }
    final problem = ChatFiles.problem(f.name, bytes.length);
    if (problem != null) {
      showKivoraSnack(context, problem, error: true);
      return;
    }
    setState(() => _attachment = ChatAttachment(f.name, bytes));
  }

  Future<void> _pickMention() async {
    final branchId = _branchId;
    if (branchId == null) return;
    final choice = await showModalBottomSheet<Object>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _MentionPicker(branchId: branchId),
    );
    if (!mounted || choice == null) return;
    setState(() {
      if (choice == 'everyone') {
        _mentionAll = true;
        _mention = null;
      } else if (choice is DirectoryMember) {
        _mention = choice;
        _mentionAll = false;
      }
    });
  }

  Future<void> _send() async {
    setState(() => _sending = true);
    try {
      final text = _text.text.trim();
      await _chat.send(
        // A tagged member is named in the message so everyone sees who was tagged.
        body: _mention != null ? '@${_mention!.displayName} $text'.trim() : text,
        attachment: _attachment,
        mentionAll: _mentionAll,
        mentions: _mention == null ? const [] : [_mention!.userId],
      );
      _text.clear();
      setState(() {
        _attachment = null;
        _mentionAll = false;
        _mention = null;
      });
    } catch (e) {
      // The text and attachment stay in the composer so the user can retry.
      if (mounted) {
        showKivoraSnack(context, '${kErrorText(e)} ${tr('Your message was kept; tap send to try again.')}',
            error: true);
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _startVoice() async {
    try {
      await _voice.start(onLimit: _sendVoice);
      if (mounted) setState(() {});
    } catch (e) {
      if (mounted) showKivoraSnack(context, kErrorText(e), error: true);
    }
  }

  Future<void> _cancelVoice() async {
    await _voice.cancel();
    if (mounted) setState(() {});
  }

  /// Stops the recording and sends it as a voice note (uploaded to the branch
  /// chat storage with the same progress bar as other files).
  Future<void> _sendVoice() async {
    if (!_voice.isRecording || _sending) return;
    setState(() => _sending = true);
    try {
      final rec = await _voice.stop();
      if (rec == null) return;
      await _chat.send(attachment: ChatAttachment(rec.fileName, rec.bytes), voiceDurationMs: rec.durationMs);
    } catch (e) {
      if (mounted) showKivoraSnack(context, kErrorText(e), error: true);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _toggleLock() async {
    final branchId = _branchId;
    if (branchId == null) return;
    final lock = !_locked;
    try {
      await BranchProfileService().update(branchId, {'chat_locked': lock});
      if (mounted) {
        showKivoraSnack(context, lock ? 'Chat locked. Only admins can send messages.' : 'Chat unlocked.');
      }
    } catch (e) {
      if (mounted) showKivoraSnack(context, kErrorText(e), error: true);
    }
  }

  Future<void> _messageActions(ChatMessage m) async {
    final mine = m.senderId == _me;
    final allowSenderDelete = BranchProfileService().current?.chatAllowDeleteForEveryone ?? true;
    final canDeleteAll = !m.deletedForEveryone && (_canModerate || (mine && allowSenderDelete));
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (m.hasAttachment)
            ListTile(
              leading: const Icon(Icons.open_in_new),
              title: Text(tr('Open attachment')),
              onTap: () => Navigator.pop(ctx, 'open'),
            ),
          if (_canModerate && !m.deletedForEveryone)
            ListTile(
              leading: Icon(m.isPinned ? Icons.push_pin_outlined : Icons.push_pin),
              title: Text(m.isPinned ? 'Unpin' : 'Pin message'),
              onTap: () => Navigator.pop(ctx, 'pin'),
            ),
          ListTile(
            leading: const Icon(Icons.visibility_off_outlined),
            title: Text(tr('Delete for me')),
            onTap: () => Navigator.pop(ctx, 'me'),
          ),
          if (canDeleteAll)
            ListTile(
              leading: Icon(Icons.delete_forever_outlined, color: KivoraColors.error),
              title: Text(tr('Delete for everyone'), style: TextStyle(color: KivoraColors.error)),
              onTap: () => Navigator.pop(ctx, 'all'),
            ),
        ]),
      ),
    );
    if (action == null || !mounted) return;
    try {
      switch (action) {
        case 'open':
          await _chat.openAttachment(m);
        case 'pin':
          await _chat.setPinned(m.id, !m.isPinned);
        case 'me':
          await _chat.deleteForMe(m.id);
        case 'all':
          final ok = await confirmKivora(context,
              title: 'Delete for everyone?',
              message: 'The message and any attachment will be removed for everyone in the branch.',
              confirmLabel: 'Delete',
              destructive: true);
          if (ok) await _chat.deleteForEveryone(m.id);
      }
    } catch (e) {
      if (mounted) showKivoraSnack(context, kErrorText(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final branchId = _branchId;
    return Scaffold(
      backgroundColor: KivoraColors.background,
      appBar: kivoraAppBar(context, tr('Branch chat'),
          onBack: () => context.canPop()
              ? context.pop()
              : context.go(KivoraService().isManagerOrAdmin ? '/manager/dashboard' : '/member/home'),
          actions: [
            ListenableBuilder(
              listenable: Listenable.merge([_perms, BranchProfileService()]),
              builder: (context, _) => _perms.isManager
                  ? IconButton(
                      key: const Key('chat-lock'),
                      tooltip: _locked ? 'Unlock chat' : 'Lock chat',
                      icon: Icon(_locked ? Icons.lock : Icons.lock_open, color: KivoraColors.textSecondary),
                      onPressed: _toggleLock,
                    )
                  : const SizedBox.shrink(),
            ),
          ]),
      body: branchId == null
          ? const KivoraEmptyView(icon: Icons.apartment_outlined, title: 'No branch yet')
          : ListenableBuilder(
              listenable: Listenable.merge([_chat, _perms, BranchProfileService()]),
              builder: (context, _) {
                final pinned = _chat.pinned;
                return Column(children: [
                  if (!_chat.connected)
                    Container(
                      key: const Key('chat-reconnecting'),
                      width: double.infinity,
                      color: KivoraColors.warningSurface,
                      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 12),
                      child: Text(tr('Reconnecting… new messages will appear when the connection is back.'),
                          style: TextStyle(fontSize: 12, color: KivoraColors.warning)),
                    ),
                  if (pinned.isNotEmpty) _PinnedBar(messages: pinned, onTap: _messageActions),
                  Expanded(child: _messageList()),
                  if (_chat.uploadProgress != null) LinearProgressIndicator(value: _chat.uploadProgress, minHeight: 3),
                  _composer(),
                ]);
              },
            ),
    );
  }

  Widget _messageList() {
    if (_chat.loading && _chat.messages.isEmpty) return const KivoraLoadingView();
    if (_chat.error != null && _chat.messages.isEmpty) {
      return KivoraErrorView(message: _chat.error!, onRetry: _chat.refresh);
    }
    if (_chat.messages.isEmpty) {
      return const KivoraEmptyView(
          icon: Icons.forum_outlined, title: 'No messages yet', message: 'Say hello to your branch.');
    }
    final items = _chat.messages;
    return ListView.builder(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
      itemCount: items.length,
      itemBuilder: (_, i) => _Bubble(
        message: items[i],
        mine: items[i].senderId == _me,
        onLongPress: () => _messageActions(items[i]),
        onOpen: () async {
          try {
            await _chat.openAttachment(items[i]);
          } catch (e) {
            if (mounted) showKivoraSnack(context, kErrorText(e), error: true);
          }
        },
      ),
    );
  }

  Widget _composer() {
    if (!_canSend) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        color: KivoraColors.surface,
        child: SafeArea(
          top: false,
          child: Row(children: [
            Icon(Icons.lock, size: 18, color: KivoraColors.textMuted),
            const SizedBox(width: 8),
            Expanded(
              child: Text(tr('An admin has locked this chat. Only admins can send messages.'),
                  style: TextStyle(color: KivoraColors.textSecondary)),
            ),
          ]),
        ),
      );
    }
    return Container(
      color: KivoraColors.surface,
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
      child: SafeArea(
        top: false,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (_attachment != null || _mentionAll || _mention != null)
            Wrap(spacing: 6, children: [
              if (_attachment != null)
                InputChip(
                  avatar: const Icon(Icons.attach_file, size: 16),
                  label: Text('${_attachment!.name} · ${ChatFiles.formatSize(_attachment!.bytes.length)}',
                      overflow: TextOverflow.ellipsis),
                  onDeleted: _sending ? null : () => setState(() => _attachment = null),
                ),
              if (_mentionAll)
                InputChip(
                  label: Text(tr('@everyone')),
                  onDeleted: () => setState(() => _mentionAll = false),
                ),
              if (_mention != null)
                InputChip(
                  label: Text('@${_mention!.displayName}'),
                  onDeleted: () => setState(() => _mention = null),
                ),
            ]),
          if (_voice.isRecording)
            VoiceRecordingBar(recorder: _voice, onCancel: _cancelVoice, onSend: _sendVoice)
          else
            Row(children: [
              IconButton(
                tooltip: 'Attach a file',
                icon: Icon(Icons.attach_file, color: KivoraColors.textSecondary),
                onPressed: _sending ? null : _pickFile,
              ),
              if (_canModerate)
                IconButton(
                  key: const Key('chat-mention'),
                  tooltip: 'Tag everyone or a member',
                  icon: Icon(Icons.alternate_email, color: KivoraColors.textSecondary),
                  onPressed: _sending ? null : _pickMention,
                ),
              Expanded(
                child: TextField(
                  key: const Key('chat-input'),
                  controller: _text,
                  minLines: 1,
                  maxLines: 5,
                  maxLength: 4000,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(hintText: 'Message', counterText: '', isDense: true),
                ),
              ),
              IconButton(
                key: const Key('chat-voice'),
                tooltip: 'Record a voice note',
                icon: Icon(Icons.mic_none, color: KivoraColors.textSecondary),
                onPressed: _sending ? null : _startVoice,
              ),
              IconButton(
                key: const Key('chat-send'),
                tooltip: 'Send',
                icon: _sending
                    ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                    : Icon(Icons.send, color: KivoraColors.primary),
                onPressed: _sending ? null : _send,
              ),
            ]),
        ]),
      ),
    );
  }
}

class _PinnedBar extends StatelessWidget {
  final List<ChatMessage> messages;
  final void Function(ChatMessage) onTap;
  const _PinnedBar({required this.messages, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final m = messages.last;
    return Material(
      color: KivoraColors.primarySubtle,
      child: InkWell(
        onTap: () => onTap(m),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(children: [
            Icon(Icons.push_pin, size: 16, color: KivoraColors.primary),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '${messages.length > 1 ? '${messages.length} pinned · ' : ''}${m.senderName}: '
                '${m.body.isNotEmpty ? m.body : (m.attachmentName ?? 'Attachment')}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, color: KivoraColors.textPrimary),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  final ChatMessage message;
  final bool mine;
  final VoidCallback onLongPress;
  final VoidCallback onOpen;
  const _Bubble({required this.message, required this.mine, required this.onLongPress, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final m = message;
    final bg = mine ? KivoraColors.primary : KivoraColors.surface;
    final fg = mine ? Colors.white : KivoraColors.textPrimary;
    final sub = mine ? Colors.white70 : KivoraColors.textMuted;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: mine ? MainAxisAlignment.end : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (!mine) ...[
            KivoraAvatar(name: m.senderName, imageUrl: m.senderAvatar, radius: 14),
            const SizedBox(width: 6),
          ],
          Flexible(
            child: GestureDetector(
              onLongPress: onLongPress,
              onSecondaryTap: onLongPress,
              child: Container(
                constraints: const BoxConstraints(maxWidth: 320),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(14),
                  border: mine ? null : Border.all(color: KivoraColors.border),
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (!mine)
                    Wrap(spacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                      Text(m.senderName, style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: sub)),
                      RoleBadges(userId: m.senderId, max: 1),
                    ]),
                  if (m.deletedForEveryone)
                    Text(tr('This message was deleted'), style: TextStyle(fontStyle: FontStyle.italic, color: sub))
                  else ...[
                    if (m.mentionAll)
                      Text(tr('@everyone'),
                          style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: mine ? Colors.white : KivoraColors.primary)),
                    if (m.isVoice)
                      VoiceNotePlayer(
                        id: m.id,
                        loadUrl: () => ChatService().previewUrl(m),
                        durationMs: m.voiceDurationMs,
                        color: fg,
                      )
                    else if (m.hasAttachment)
                      _AttachmentTile(message: m, fg: fg, onOpen: onOpen),
                    if (m.body.isNotEmpty) Text(m.body, style: TextStyle(color: fg, height: 1.35)),
                  ],
                  const SizedBox(height: 2),
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    if (m.isPinned) Icon(Icons.push_pin, size: 11, color: sub),
                    Text(kFormatTime(m.createdAt), style: TextStyle(fontSize: 10.5, color: sub)),
                  ]),
                ]),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AttachmentTile extends StatelessWidget {
  final ChatMessage message;
  final Color fg;
  final VoidCallback onOpen;
  const _AttachmentTile({required this.message, required this.fg, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final m = message;
    final file = InkWell(
      onTap: onOpen,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(m.isImage ? Icons.image_outlined : Icons.insert_drive_file_outlined, color: fg, size: 20),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              '${m.attachmentName ?? 'File'}${m.attachmentSize != null ? ' · ${ChatFiles.formatSize(m.attachmentSize!)}' : ''}',
              style: TextStyle(color: fg, decoration: TextDecoration.underline, fontSize: 13),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ]),
      ),
    );
    if (!m.isImage) return file;
    return FutureBuilder<String?>(
      future: ChatService().previewUrl(m),
      builder: (context, snap) {
        final url = snap.data;
        if (url == null) return file;
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          GestureDetector(
            onTap: onOpen,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: CachedNetworkImage(
                imageUrl: url,
                cacheKey: m.attachmentPath,
                height: 180,
                fit: BoxFit.cover,
                errorWidget: (_, __, ___) => const SizedBox.shrink(),
              ),
            ),
          ),
          file,
        ]);
      },
    );
  }
}

class _MentionPicker extends StatefulWidget {
  final String branchId;
  const _MentionPicker({required this.branchId});
  @override
  State<_MentionPicker> createState() => _MentionPickerState();
}

class _MentionPickerState extends State<_MentionPicker> {
  String _query = '';
  late Future<List<DirectoryMember>> _future = DirectoryService().search(widget.branchId);

  @override
  Widget build(BuildContext context) => SizedBox(
        height: MediaQuery.of(context).size.height * 0.7,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search members'),
              onChanged: (v) => setState(() {
                _query = v;
                _future = DirectoryService().search(widget.branchId, query: _query);
              }),
            ),
          ),
          ListTile(
            leading: CircleAvatar(
                backgroundColor: KivoraColors.primarySubtle, child: Icon(Icons.groups, color: KivoraColors.primary)),
            title: Text(tr('@everyone'), style: TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Text(tr('Notify everyone in the branch')),
            onTap: () => Navigator.pop(context, 'everyone'),
          ),
          const Divider(height: 1),
          Expanded(
            child: FutureBuilder<List<DirectoryMember>>(
              future: _future,
              builder: (context, snap) {
                if (snap.hasError) return Center(child: Text(kErrorText(snap.error!)));
                if (!snap.hasData) return const KivoraLoadingView();
                final me = AuthService().currentUserId;
                final people = snap.data!.where((p) => p.userId != me).toList();
                if (people.isEmpty) return Center(child: Text(tr('No members found.')));
                return ListView.builder(
                  itemCount: people.length,
                  itemBuilder: (_, i) => ListTile(
                    leading: KivoraAvatar(name: people[i].displayName, imageUrl: people[i].avatarUrl, radius: 18),
                    title: Text(people[i].displayName),
                    subtitle: Text(people[i].email),
                    onTap: () => Navigator.pop(context, people[i]),
                  ),
                );
              },
            ),
          ),
        ]),
      );
}
