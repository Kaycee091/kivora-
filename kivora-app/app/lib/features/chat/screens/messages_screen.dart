import 'dart:async';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/l10n/strings.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/direct_message_service.dart';
import '../../../core/services/kivora_service.dart';
import '../../../core/theme/kivora_theme.dart';
import '../../../core/widgets/kivora_states.dart';
import '../../../core/widgets/voice_note.dart';

/// Personal messages: conversations with unread counts.
class MessagesScreen extends StatefulWidget {
  const MessagesScreen({super.key});
  @override
  State<MessagesScreen> createState() => _MessagesScreenState();
}

class _MessagesScreenState extends State<MessagesScreen> {
  final _dm = DirectMessageService();
  String? _error;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      await _dm.loadConversations();
      if (mounted) setState(() => _error = null);
    } catch (e) {
      if (mounted) setState(() => _error = kErrorText(e));
    } finally {
      if (mounted) setState(() => _loaded = true);
    }
  }

  Future<void> _newMessage() async {
    final contact = await showModalBottomSheet<MessageContact>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _ContactPicker(),
    );
    if (contact != null && mounted) {
      context.push('/messages/${contact.userId}?name=${Uri.encodeComponent(contact.name)}');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KivoraColors.background,
      appBar: kivoraAppBar(context, tr('Messages'),
          onBack: () => context.canPop()
              ? context.pop()
              : context.go(KivoraService().isManagerOrAdmin ? '/manager/dashboard' : '/member/home')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _newMessage,
        icon: const Icon(Icons.edit_outlined),
        label: Text(tr('New message')),
      ),
      body: ListenableBuilder(
        listenable: _dm,
        builder: (context, _) {
          if (!_loaded) return const KivoraLoadingView();
          if (_error != null && _dm.conversations.isEmpty) return KivoraErrorView(message: _error!, onRetry: _load);
          if (_dm.conversations.isEmpty) {
            return KivoraEmptyView(
              icon: Icons.mail_outline,
              title: 'No messages yet',
              message: KivoraService().isManagerOrAdmin
                  ? 'Start a conversation with a member.'
                  : 'Send a private message to a branch admin.',
            );
          }
          return RefreshIndicator(
            onRefresh: _load,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(vertical: 8),
              itemCount: _dm.conversations.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (_, i) {
                final c = _dm.conversations[i];
                return ListTile(
                  leading: KivoraAvatar(name: c.name, imageUrl: c.avatarUrl, radius: 22),
                  title: Row(children: [
                    Expanded(
                      child: Text(c.name,
                          style: TextStyle(
                              fontWeight: c.unread > 0 ? FontWeight.bold : FontWeight.w600,
                              color: KivoraColors.textPrimary)),
                    ),
                    Text(kRelative(c.lastAt), style: TextStyle(fontSize: 11, color: KivoraColors.textMuted)),
                  ]),
                  subtitle: Row(children: [
                    Expanded(
                      child: Text('${c.lastFromMe ? 'You: ' : ''}${c.lastBody}',
                          maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                    if (c.unread > 0)
                      Container(
                        margin: const EdgeInsets.only(left: 8),
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(color: KivoraColors.primary, borderRadius: BorderRadius.circular(10)),
                        child: Text('${c.unread}',
                            style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold)),
                      ),
                  ]),
                  onTap: () => context.push('/messages/${c.otherUserId}?name=${Uri.encodeComponent(c.name)}'),
                );
              },
            ),
          );
        },
      ),
    );
  }
}

class _ContactPicker extends StatefulWidget {
  const _ContactPicker();
  @override
  State<_ContactPicker> createState() => _ContactPickerState();
}

class _ContactPickerState extends State<_ContactPicker> {
  // Loaded once when the sheet opens (not again when the keyboard or size changes).
  final _contacts = DirectMessageService().contacts();

  @override
  Widget build(BuildContext context) => SizedBox(
        height: MediaQuery.of(context).size.height * 0.6,
        child: FutureBuilder<List<MessageContact>>(
          future: _contacts,
          builder: (context, snap) {
            if (snap.hasError) return Center(child: Text(kErrorText(snap.error!)));
            if (!snap.hasData) return const KivoraLoadingView();
            final people = snap.data!;
            if (people.isEmpty) return Center(child: Text(tr('There is no one you can message yet.')));
            return ListView.builder(
              itemCount: people.length,
              itemBuilder: (_, i) => ListTile(
                leading: KivoraAvatar(name: people[i].name, imageUrl: people[i].avatarUrl, radius: 18),
                title: Text(people[i].name),
                subtitle: Text(people[i].isAdmin ? 'Branch admin' : 'Member'),
                onTap: () => Navigator.pop(context, people[i]),
              ),
            );
          },
        ),
      );
}

/// One conversation, updated in realtime.
class ConversationScreen extends StatefulWidget {
  final String otherUserId;
  final String? name;
  const ConversationScreen({super.key, required this.otherUserId, this.name});
  @override
  State<ConversationScreen> createState() => _ConversationScreenState();
}

class _ConversationScreenState extends State<ConversationScreen> {
  final _dm = DirectMessageService();
  final _text = TextEditingController();
  final _scroll = ScrollController();
  final _voice = VoiceRecorder();
  List<DirectMessage> _messages = [];
  StreamSubscription<DirectMessage>? _sub;
  StreamSubscription<DirectMessage>? _changedSub;
  bool _loading = true;
  bool _sending = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
    _sub = _dm.incoming.listen((m) {
      if (m.senderId != widget.otherUserId || !mounted) return;
      if (_messages.any((x) => x.id == m.id)) return;
      setState(() => _messages = [..._messages, m]);
      _dm.markRead(widget.otherUserId);
      _toEnd();
    });
    // A message deleted for everyone (by the other person or an admin).
    _changedSub = _dm.changed.listen((m) {
      if (!mounted) return;
      final i = _messages.indexWhere((x) => x.id == m.id);
      if (i < 0) return;
      setState(() => _messages = [..._messages]..[i] = m);
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _changedSub?.cancel();
    _voice.dispose();
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _toEnd() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
      });

  Future<void> _load() async {
    try {
      final list = await _dm.thread(widget.otherUserId);
      if (!mounted) return;
      setState(() {
        _messages = list;
        _loading = false;
        _error = null;
      });
      _toEnd();
      await _dm.markRead(widget.otherUserId);
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'Could not load this conversation.';
        });
      }
    }
  }

  Future<void> _send() async {
    setState(() => _sending = true);
    try {
      final m = await _dm.send(widget.otherUserId, _text.text);
      _text.clear();
      if (mounted) setState(() => _messages = [..._messages, m]);
      _toEnd();
    } catch (e) {
      if (mounted) showKivoraSnack(context, kErrorText(e), error: true);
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

  Future<void> _sendVoice() async {
    if (!_voice.isRecording || _sending) return;
    setState(() => _sending = true);
    try {
      final rec = await _voice.stop();
      if (rec == null) return;
      final m = await _dm.send(widget.otherUserId, '', voice: rec);
      if (mounted) setState(() => _messages = [..._messages, m]);
      _toEnd();
    } catch (e) {
      if (mounted) showKivoraSnack(context, kErrorText(e), error: true);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _actions(DirectMessage m, bool mine) async {
    if (!_dm.supportsExtras) {
      showKivoraSnack(context, tr('Deleting personal messages needs the latest Kivora database update.'), error: true);
      return;
    }
    // The sender, or a branch admin in this conversation, can delete for both.
    final canAll = !m.deletedForEveryone && (mine || KivoraService().isManagerOrAdmin);
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            key: const Key('dm-delete-me'),
            leading: const Icon(Icons.delete_outline),
            title: Text(tr('Delete for me')),
            onTap: () => Navigator.pop(ctx, 'me'),
          ),
          if (canAll)
            ListTile(
              key: const Key('dm-delete-all'),
              leading: Icon(Icons.delete_forever_outlined, color: KivoraColors.error),
              title: Text(tr('Delete for everyone'), style: TextStyle(color: KivoraColors.error)),
              onTap: () => Navigator.pop(ctx, 'all'),
            ),
        ]),
      ),
    );
    if (action == null || !mounted) return;
    try {
      if (action == 'all') {
        final ok = await confirmKivora(context,
            title: 'Delete for everyone?',
            message: 'The message and any voice note will be removed for both of you.',
            confirmLabel: 'Delete',
            destructive: true);
        if (!ok) return;
        await _dm.delete(m, forEveryone: true);
        if (mounted) {
          setState(() => _messages = [for (final x in _messages) x.id == m.id ? x.copyWith(deleted: true) : x]);
        }
      } else {
        await _dm.delete(m, forEveryone: false);
        if (mounted) setState(() => _messages = _messages.where((x) => x.id != m.id).toList());
      }
    } catch (e) {
      if (mounted) showKivoraSnack(context, kErrorText(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = AuthService().currentUserId ?? 'me';
    return Scaffold(
      backgroundColor: KivoraColors.background,
      appBar: kivoraAppBar(context, widget.name ?? tr('Messages'),
          onBack: () => context.canPop() ? context.pop() : context.go('/messages')),
      body: Column(children: [
        Expanded(
          child: _loading
              ? const KivoraLoadingView()
              : _error != null
                  ? KivoraErrorView(message: _error!, onRetry: _load)
                  : _messages.isEmpty
                      ? const KivoraEmptyView(icon: Icons.mail_outline, title: 'Start the conversation')
                      : ListView.builder(
                          controller: _scroll,
                          padding: const EdgeInsets.all(12),
                          itemCount: _messages.length,
                          itemBuilder: (_, i) {
                            final m = _messages[i];
                            final mine = m.senderId == me;
                            final fg = mine ? Colors.white : KivoraColors.textPrimary;
                            final sub = mine ? Colors.white70 : KivoraColors.textMuted;
                            return Align(
                              alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
                              child: GestureDetector(
                                key: Key('dm-message-${m.id}'),
                                onLongPress: () => _actions(m, mine),
                                onSecondaryTap: () => _actions(m, mine),
                                child: Container(
                                  constraints: const BoxConstraints(maxWidth: 320),
                                  margin: const EdgeInsets.symmetric(vertical: 4),
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                  decoration: BoxDecoration(
                                    color: mine ? KivoraColors.primary : KivoraColors.surface,
                                    borderRadius: BorderRadius.circular(14),
                                    border: mine ? null : Border.all(color: KivoraColors.border),
                                  ),
                                  child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                                    if (m.deletedForEveryone)
                                      Text(tr('This message was deleted'),
                                          style: TextStyle(fontStyle: FontStyle.italic, color: sub))
                                    else ...[
                                      if (m.isVoice)
                                        VoiceNotePlayer(
                                          id: m.id,
                                          loadUrl: () => _dm.audioUrl(m),
                                          durationMs: m.voiceDurationMs,
                                          color: fg,
                                        ),
                                      if (m.body.isNotEmpty) Text(m.body, style: TextStyle(color: fg)),
                                    ],
                                    Text(
                                      '${kFormatTime(m.createdAt)}${mine && m.readAt != null ? ' · Read' : ''}',
                                      style: TextStyle(fontSize: 10.5, color: sub),
                                    ),
                                  ]),
                                ),
                              ),
                            );
                          },
                        ),
        ),
        ListenableBuilder(
          listenable: _dm,
          builder: (context, _) => _dm.uploadProgress == null
              ? const SizedBox.shrink()
              : LinearProgressIndicator(value: _dm.uploadProgress, minHeight: 3),
        ),
        Container(
          color: KivoraColors.surface,
          padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
          child: SafeArea(
            top: false,
            child: _voice.isRecording
                ? VoiceRecordingBar(recorder: _voice, onCancel: _cancelVoice, onSend: _sendVoice)
                : Row(children: [
                    Expanded(
                      child: TextField(
                        key: const Key('dm-input'),
                        controller: _text,
                        minLines: 1,
                        maxLines: 5,
                        maxLength: 4000,
                        textCapitalization: TextCapitalization.sentences,
                        decoration: const InputDecoration(hintText: 'Message', counterText: '', isDense: true),
                      ),
                    ),
                    ListenableBuilder(
                      listenable: _dm,
                      builder: (context, _) => _dm.supportsExtras
                          ? IconButton(
                              key: const Key('dm-voice'),
                              tooltip: 'Record a voice note',
                              icon: Icon(Icons.mic_none, color: KivoraColors.textSecondary),
                              onPressed: _sending ? null : _startVoice,
                            )
                          : const SizedBox.shrink(),
                    ),
                    IconButton(
                      key: const Key('dm-send'),
                      tooltip: 'Send',
                      icon: Icon(Icons.send, color: KivoraColors.primary),
                      onPressed: _sending ? null : _send,
                    ),
                  ]),
          ),
        ),
      ]),
    );
  }
}
