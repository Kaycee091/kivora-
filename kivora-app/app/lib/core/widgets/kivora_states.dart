import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import '../l10n/strings.dart';
import '../services/branch_data_service.dart';
import '../theme/kivora_theme.dart';

// Shared loading / empty / error states, chips, avatars, dialogs and
// formatting, so every screen behaves the same way.

// ---------------------------------------------------------------------------
// Formatting
// ---------------------------------------------------------------------------

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

String kFormatDate(DateTime d) => '${d.day} ${_months[d.month - 1]} ${d.year}';
String kFormatShortDate(DateTime d) => '${_weekdays[d.weekday - 1]}, ${d.day} ${_months[d.month - 1]}';
String kFormatTime(DateTime d) {
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  return '$h:${d.minute.toString().padLeft(2, '0')} ${d.hour < 12 ? 'AM' : 'PM'}';
}

String kFormatDateTime(DateTime d) => '${kFormatDate(d)}, ${kFormatTime(d)}';

String kFormatDuration(int seconds) {
  if (seconds <= 0) return '0m';
  final h = seconds ~/ 3600;
  final m = (seconds % 3600) ~/ 60;
  return h > 0 ? '${h}h ${m}m' : '${m}m';
}

String kRelative(DateTime d) {
  final diff = DateTime.now().difference(d);
  if (diff.inMinutes < 1) return 'Just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes} min ago';
  if (diff.inHours < 24) return '${diff.inHours} h ago';
  if (diff.inDays == 1) return 'Yesterday';
  if (diff.inDays < 7) return '${diff.inDays} days ago';
  return kFormatDate(d);
}

bool kSameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

// ---------------------------------------------------------------------------
// States
// ---------------------------------------------------------------------------

class KivoraLoadingView extends StatelessWidget {
  final String? message;
  const KivoraLoadingView({super.key, this.message});

  @override
  Widget build(BuildContext context) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: KivoraColors.primary),
            if (message != null) ...[
              const SizedBox(height: 12),
              Text(tr(message!), style: TextStyle(color: KivoraColors.textSecondary)),
            ],
          ],
        ),
      );
}

class KivoraEmptyView extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? message;
  final String? actionLabel;
  final VoidCallback? onAction;

  const KivoraEmptyView({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(color: KivoraColors.primarySubtle, shape: BoxShape.circle),
                child: Icon(icon, size: 40, color: KivoraColors.primary),
              ),
              const SizedBox(height: 16),
              Text(tr(title),
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary)),
              if (message != null) ...[
                const SizedBox(height: 6),
                Text(tr(message!),
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 13.5, color: KivoraColors.textSecondary, height: 1.4)),
              ],
              if (actionLabel != null && onAction != null) ...[
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: onAction,
                  style: FilledButton.styleFrom(backgroundColor: KivoraColors.primary),
                  child: Text(tr(actionLabel!)),
                ),
              ],
            ],
          ),
        ),
      );
}

class KivoraErrorView extends StatelessWidget {
  final String message;
  final VoidCallback? onRetry;
  const KivoraErrorView({super.key, required this.message, this.onRetry});

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.cloud_off_outlined, size: 44, color: KivoraColors.error),
              const SizedBox(height: 12),
              Text(tr(message), textAlign: TextAlign.center, style: TextStyle(color: KivoraColors.textSecondary)),
              if (onRetry != null) ...[
                const SizedBox(height: 12),
                OutlinedButton.icon(onPressed: onRetry, icon: const Icon(Icons.refresh), label: Text(tr('Try again'))),
              ],
            ],
          ),
        ),
      );
}

/// Loads [load] once (and again on pull-to-refresh / retry) and renders the
/// loading, error, empty and data states consistently.
class KivoraAsyncList<T> extends StatefulWidget {
  final Future<List<T>> Function() load;
  final Widget Function(BuildContext context, List<T> items, Future<void> Function() reload) builder;
  final Widget empty;
  final Listenable? refreshOn;

  const KivoraAsyncList({super.key, required this.load, required this.builder, required this.empty, this.refreshOn});

  @override
  State<KivoraAsyncList<T>> createState() => _KivoraAsyncListState<T>();
}

class _KivoraAsyncListState<T> extends State<KivoraAsyncList<T>> {
  List<T>? _items;
  String? _error;

  @override
  void initState() {
    super.initState();
    _reload();
    widget.refreshOn?.addListener(_reload);
  }

  @override
  void dispose() {
    widget.refreshOn?.removeListener(_reload);
    super.dispose();
  }

  Future<void> _reload() async {
    try {
      final items = await widget.load();
      if (mounted) {
        setState(() {
          _items = items;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e is StateError ? e.message : 'Something went wrong.');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null && _items == null) return KivoraErrorView(message: _error!, onRetry: _reload);
    if (_items == null) return const KivoraLoadingView();
    if (_items!.isEmpty) {
      return RefreshIndicator(
        onRefresh: _reload,
        child: LayoutBuilder(
          builder: (_, c) => SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            child: SizedBox(height: c.maxHeight, child: widget.empty),
          ),
        ),
      );
    }
    return RefreshIndicator(onRefresh: _reload, child: widget.builder(context, _items!, _reload));
  }
}

// ---------------------------------------------------------------------------
// Chips, avatars, cards
// ---------------------------------------------------------------------------

class KivoraStatusPill extends StatelessWidget {
  final String status;
  final String? label;
  const KivoraStatusPill({super.key, required this.status, this.label});

  static (Color, Color) colorsFor(String s) {
    switch (s) {
      case 'approved':
      case 'completed':
      case 'present':
      case 'passed':
      case 'reviewed':
      case 'active':
      case 'scheduled':
        return (KivoraColors.success, KivoraColors.successSurface);
      case 'pending':
      case 'pending_review':
      case 'late':
      case 'needs_review':
      case 'needs_information':
      case 'needs_resubmission':
      case 'in_progress':
        return (KivoraColors.warning, KivoraColors.warningSurface);
      case 'rejected':
      case 'failed':
      case 'absent':
      case 'cancelled':
      case 'inactive':
        return (KivoraColors.error, KivoraColors.errorSurface);
      default:
        return (KivoraColors.textSecondary, KivoraColors.surfaceMuted);
    }
  }

  static String labelFor(String s) =>
      const {
        'needs_information': 'More info needed',
        'needs_review': 'Needs review',
        'pending_review': 'Pending review',
        'needs_resubmission': 'Resubmit',
        'in_progress': 'In progress',
        'unavailable': 'Unavailable',
        'completed': 'Completed',
      }[s] ??
      (s.isEmpty ? '' : s[0].toUpperCase() + s.substring(1).replaceAll('_', ' '));

  @override
  Widget build(BuildContext context) {
    final (fg, bg) = colorsFor(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(20)),
      child:
          Text(tr(label ?? labelFor(status)), style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: fg)),
    );
  }
}

class KivoraAvatar extends StatelessWidget {
  final String name;
  final String? imageUrl;
  final double radius;
  const KivoraAvatar({super.key, required this.name, this.imageUrl, this.radius = 20});

  factory KivoraAvatar.person(PersonRef p, {String? url, double radius = 20}) =>
      KivoraAvatar(name: p.name, imageUrl: url, radius: radius);

  String get _initials {
    final parts = name.trim().split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    return (parts.first[0] + (parts.length > 1 ? parts.last[0] : '')).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final hasImage = imageUrl != null && imageUrl!.startsWith('http');
    return CircleAvatar(
      radius: radius,
      backgroundColor: KivoraColors.primaryLight,
      backgroundImage: hasImage ? CachedNetworkImageProvider(imageUrl!) : null,
      onBackgroundImageError: hasImage ? (_, __) {} : null,
      child: hasImage
          ? null
          : Text(_initials,
              style: TextStyle(fontSize: radius * 0.7, fontWeight: FontWeight.bold, color: KivoraColors.primaryDark)),
    );
  }
}

class KivoraCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  const KivoraCard({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.onTap});

  @override
  Widget build(BuildContext context) => Material(
        color: KivoraColors.surface,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: KivoraColors.border),
            ),
            child: child,
          ),
        ),
      );
}

class KivoraInfoRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  const KivoraInfoRow({super.key, required this.icon, required this.label, required this.value});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 18, color: KivoraColors.primary),
            const SizedBox(width: 12),
            SizedBox(
              width: 120,
              child: Text(tr(label), style: TextStyle(fontSize: 13, color: KivoraColors.textSecondary)),
            ),
            Expanded(
              child: Text(value,
                  textAlign: TextAlign.right,
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: KivoraColors.textPrimary)),
            ),
          ],
        ),
      );
}

/// Segmented filter chips used by list screens.
class KivoraFilterBar extends StatelessWidget {
  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelected;
  const KivoraFilterBar({super.key, required this.labels, required this.selected, required this.onSelected});

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            for (var i = 0; i < labels.length; i++)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text(tr(labels[i])),
                  selected: selected == i,
                  selectedColor: KivoraColors.primary,
                  labelStyle: TextStyle(
                      color: selected == i ? Colors.white : KivoraColors.textPrimary, fontWeight: FontWeight.w600),
                  onSelected: (_) => onSelected(i),
                ),
              ),
          ],
        ),
      );
}

PreferredSizeWidget kivoraAppBar(BuildContext context, String title, {List<Widget>? actions, VoidCallback? onBack}) =>
    AppBar(
      backgroundColor: KivoraColors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      leading: IconButton(
        icon: Icon(Icons.arrow_back, color: KivoraColors.textPrimary),
        tooltip: tr('Back'),
        onPressed: onBack ??
            () {
              if (Navigator.of(context).canPop()) Navigator.of(context).pop();
            },
      ),
      title:
          Text(tr(title), style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary)),
      centerTitle: true,
      actions: actions,
    );

// ---------------------------------------------------------------------------
// Feedback & dialogs
// ---------------------------------------------------------------------------

void showKivoraSnack(BuildContext context, String message, {bool error = false}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(tr(message)),
      backgroundColor: error ? KivoraColors.error : KivoraColors.primaryDark,
      behavior: SnackBarBehavior.floating,
    ));
}

String kErrorText(Object e, [String fallback = 'Something went wrong. Please try again.']) =>
    tr(e is StateError ? e.message : fallback);

Future<bool> confirmKivora(BuildContext context,
    {required String title, required String message, String confirmLabel = 'Confirm', bool destructive = false}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(tr(title)),
      content: Text(tr(message)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Cancel'))),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: destructive ? KivoraColors.error : KivoraColors.primary),
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(tr(confirmLabel)),
        ),
      ],
    ),
  );
  return ok ?? false;
}

/// Asks for a note (optional unless [required]). Returns null when cancelled.
Future<String?> askKivoraReason(BuildContext context,
    {required String title,
    String? message,
    String hint = 'Add a note (optional)',
    String confirmLabel = 'Submit',
    bool required = false}) {
  final ctrl = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) => AlertDialog(
        title: Text(tr(title)),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (message != null) ...[
            Text(tr(message), style: TextStyle(color: KivoraColors.textSecondary)),
            const SizedBox(height: 12),
          ],
          TextField(
            controller: ctrl,
            autofocus: true,
            maxLines: 3,
            maxLength: 500,
            onChanged: (_) => setLocal(() {}),
            decoration: InputDecoration(hintText: tr(hint), border: const OutlineInputBorder()),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Cancel'))),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: KivoraColors.primary),
            onPressed: required && ctrl.text.trim().isEmpty ? null : () => Navigator.pop(ctx, ctrl.text.trim()),
            child: Text(tr(confirmLabel)),
          ),
        ],
      ),
    ),
  );
}
