import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/l10n/strings.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/push_service.dart';
import '../../../core/theme/kivora_theme.dart';
import '../../../core/widgets/kivora_states.dart';

/// The user's own notification switches (migration 00019's
/// `notification_settings`). They only decide which notifications are sent to
/// the phone; every notification is still kept in the in-app list.
class NotificationPrefs {
  const NotificationPrefs({this.pushEnabled = true, this.muted = const {}});
  final bool pushEnabled;
  final Set<String> muted;

  NotificationPrefs copyWith({bool? pushEnabled, Set<String>? muted}) =>
      NotificationPrefs(pushEnabled: pushEnabled ?? this.pushEnabled, muted: muted ?? this.muted);
}

class NotificationPrefsService {
  static final NotificationPrefsService _instance = NotificationPrefsService._();
  factory NotificationPrefsService() => _instance;
  NotificationPrefsService._();

  /// The categories the database accepts, with what they cover.
  static const categories = <(String, String, IconData)>[
    ('announcement', 'Announcements', Icons.campaign_outlined),
    ('chat', 'Branch chat', Icons.forum_outlined),
    ('message', 'Personal messages', Icons.mail_outline),
    ('attendance', 'Attendance, schedules and verifications', Icons.fact_check_outlined),
    ('request', 'Membership and requests', Icons.how_to_reg_outlined),
    ('role', 'Roles and permissions', Icons.admin_panel_settings_outlined),
    ('system', 'Branch updates', Icons.apartment),
  ];

  NotificationPrefs _local = const NotificationPrefs(); // used without a backend

  bool get _live => AuthService().isLiveMode && AuthService().isLiveBackendConfigured;

  Future<NotificationPrefs> load() async {
    final uid = AuthService().currentUserId;
    if (!_live || uid == null) return _local;
    final row = await Supabase.instance.client
        .from('notification_settings')
        .select('push_enabled, muted_categories')
        .eq('user_id', uid)
        .maybeSingle();
    if (row == null) return const NotificationPrefs();
    return NotificationPrefs(
      pushEnabled: row['push_enabled'] as bool? ?? true,
      muted: {for (final c in (row['muted_categories'] as List? ?? const [])) c as String},
    );
  }

  Future<void> save(NotificationPrefs p) async {
    final uid = AuthService().currentUserId;
    if (!_live || uid == null) {
      _local = p;
      return;
    }
    await Supabase.instance.client.from('notification_settings').upsert({
      'user_id': uid,
      'push_enabled': p.pushEnabled,
      'muted_categories': p.muted.toList()..sort(),
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    });
  }
}

class NotificationSettingsScreen extends StatefulWidget {
  const NotificationSettingsScreen({super.key});
  @override
  State<NotificationSettingsScreen> createState() => _NotificationSettingsScreenState();
}

class _NotificationSettingsScreenState extends State<NotificationSettingsScreen> {
  NotificationPrefs? _prefs;
  Object? _error;
  bool _saving = false;
  BrowserPushState _browser = BrowserPushState.unavailable;
  bool _asking = false;

  @override
  void initState() {
    super.initState();
    _load();
    if (kIsWeb) {
      PushService().browserState().then((s) {
        if (mounted) setState(() => _browser = s);
      });
    }
  }

  Future<void> _askBrowser() async {
    setState(() => _asking = true);
    final s = await PushService().requestBrowserPermission();
    if (!mounted) return;
    setState(() {
      _browser = s;
      _asking = false;
    });
    if (s == BrowserPushState.allowed) showKivoraSnack(context, tr('Browser notifications are on'));
  }

  Widget _browserCard() {
    final (IconData icon, String title, String text) = switch (_browser) {
      BrowserPushState.allowed => (
          Icons.check_circle_outline,
          tr('Browser notifications are on'),
          tr('Kivora can show notifications in this browser, even when the tab is closed.'),
        ),
      BrowserPushState.blocked => (
          Icons.block,
          tr('Blocked by this browser'),
          tr('Notifications for this site are blocked. Allow them in the browser\u2019s site settings, then reload the page.'),
        ),
      _ => (
          Icons.notifications_none,
          tr('Browser notifications are off'),
          tr('Turn them on to get Kivora notifications in this browser.'),
        ),
    };
    return KivoraCard(
      key: const Key('browser-push'),
      child: Row(children: [
        Icon(icon, color: KivoraColors.primary),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 2),
            Text(text, style: TextStyle(color: KivoraColors.textMuted, fontSize: 12.5)),
          ]),
        ),
        if (_browser == BrowserPushState.notAsked) ...[
          const SizedBox(width: 8),
          FilledButton(
            key: const Key('browser-push-enable'),
            onPressed: _asking ? null : _askBrowser,
            child: Text(tr('Turn on')),
          ),
        ],
      ]),
    );
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final p = await NotificationPrefsService().load();
      if (mounted) setState(() => _prefs = p);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _save(NotificationPrefs next) async {
    final before = _prefs;
    setState(() {
      _prefs = next;
      _saving = true;
    });
    try {
      await NotificationPrefsService().save(next);
      // Turning push back on: make sure this phone is registered.
      if (next.pushEnabled && !(before?.pushEnabled ?? true)) await PushService().registerCurrentDevice();
    } catch (e) {
      if (mounted) {
        setState(() => _prefs = before);
        showKivoraSnack(context, kErrorText(e), error: true);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = _prefs;
    return Scaffold(
      backgroundColor: KivoraColors.background,
      appBar: kivoraAppBar(context, tr('Notifications'),
          onBack: () => context.canPop() ? context.pop() : context.go('/member/settings')),
      body: _error != null
          ? KivoraErrorView(message: kErrorText(_error!), onRetry: _load)
          : p == null
              ? const KivoraLoadingView()
              : ListView(padding: const EdgeInsets.all(16), children: [
                  if (kIsWeb && _browser != BrowserPushState.unavailable) ...[
                    _browserCard(),
                    const SizedBox(height: 12),
                  ],
                  KivoraCard(
                    padding: EdgeInsets.zero,
                    child: SwitchListTile.adaptive(
                      key: const Key('push-enabled'),
                      secondary: Icon(Icons.notifications_active_outlined, color: KivoraColors.primary),
                      title: Text(tr('Phone notifications')),
                      subtitle: Text(tr('Show Kivora notifications on this phone, even when the app is closed')),
                      value: p.pushEnabled,
                      onChanged: _saving ? null : (v) => _save(p.copyWith(pushEnabled: v)),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
                    child: Text(tr('Notify me about').toUpperCase(),
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: KivoraColors.textMuted,
                            letterSpacing: 0.5)),
                  ),
                  KivoraCard(
                    padding: EdgeInsets.zero,
                    child: Column(children: [
                      for (final (key, label, icon) in NotificationPrefsService.categories)
                        SwitchListTile.adaptive(
                          key: Key('notify-$key'),
                          secondary: Icon(icon, color: KivoraColors.primary),
                          title: Text(tr(label)),
                          value: !p.muted.contains(key),
                          onChanged: _saving || !p.pushEnabled
                              ? null
                              : (on) => _save(p.copyWith(muted: on ? ({...p.muted}..remove(key)) : {...p.muted, key})),
                        ),
                    ]),
                  ),
                  const SizedBox(height: 12),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text(
                      tr('These switches only change what reaches your phone. Everything still appears in the '
                          'notifications list in Kivora. You can also turn notifications off for Kivora in your phone settings.'),
                      style: TextStyle(color: KivoraColors.textMuted, fontSize: 12.5, height: 1.4),
                    ),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () => context.push('/member/notifications'),
                    icon: const Icon(Icons.inbox_outlined),
                    label: Text(tr('Open notifications list')),
                  ),
                ]),
    );
  }
}
