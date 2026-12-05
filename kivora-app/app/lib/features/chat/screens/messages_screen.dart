import 'dart:async';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/l10n/strings.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/direct_message_service.dart';
import '../../../core/services/kivora_service.dart';
import '../../../core/theme/kivora_theme.dart';
import '../../../core/widgets/kivora_states.dart';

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
  List<DirectMessage> _messages = [];
  StreamSubscription<DirectMessage>? _sub;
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
  }

  @override
  void dispose() {
    _sub?.cancel();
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
                            return Align(
                              alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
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
                                  Text(m.body, style: TextStyle(color: mine ? Colors.white : KivoraColors.textPrimary)),
                                  Text(
                                    '${kFormatTime(m.createdAt)}${mine && m.readAt != null ? ' · Read' : ''}',
                                    style: TextStyle(
                                        fontSize: 10.5, color: mine ? Colors.white70 : KivoraColors.textMuted),
                                  ),
                                ]),
                              ),
                            );
                          },
                        ),
        ),
        Container(
          color: KivoraColors.surface,
          padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
          child: SafeArea(
            top: false,
            child: Row(children: [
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
