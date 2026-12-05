import '../../../core/l10n/strings.dart';
import 'package:flutter/material.dart';
import '../../../core/services/kivora_service.dart';
import '../../../core/theme/kivora_theme.dart';
import '../../../core/widgets/kivora_states.dart';

/// A tab of a manager review screen.
class ReviewTab<T> {
  final String label;
  final bool Function(T item) include;
  final String emptyTitle;
  final String? emptyMessage;
  const ReviewTab({required this.label, required this.include, required this.emptyTitle, this.emptyMessage});
}

/// Pending/History style review screen (attendance corrections). Loads [load] for the manager's current branch and
/// reloads after every decision.
class ReviewTabsScaffold<T> extends StatefulWidget {
  final String title;
  final Future<List<T>> Function(String branchId) load;
  final List<ReviewTab<T>> tabs;
  final Widget Function(BuildContext context, T item, Future<void> Function() reload) itemBuilder;
  final Listenable? refreshOn;

  const ReviewTabsScaffold({
    super.key,
    required this.title,
    required this.load,
    required this.tabs,
    required this.itemBuilder,
    this.refreshOn,
  });

  @override
  State<ReviewTabsScaffold<T>> createState() => _ReviewTabsScaffoldState<T>();
}

class _ReviewTabsScaffoldState<T> extends State<ReviewTabsScaffold<T>> {
  List<T>? _items;
  String? _error;

  String? get _branchId => KivoraService().currentBranchId;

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
    final b = _branchId;
    if (b == null) return;
    try {
      final items = await widget.load(b);
      if (mounted) {
        setState(() {
          _items = items;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = kErrorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = _items ?? <T>[];
    return DefaultTabController(
      length: widget.tabs.length,
      child: Scaffold(
        backgroundColor: KivoraColors.background,
        appBar: AppBar(
          backgroundColor: KivoraColors.surface,
          surfaceTintColor: Colors.white,
          elevation: 0,
          title: Text(widget.title,
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary)),
          centerTitle: true,
          leading: IconButton(
            icon: Icon(Icons.arrow_back, color: KivoraColors.textPrimary),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          actions: [IconButton(onPressed: _reload, tooltip: 'Refresh', icon: const Icon(Icons.refresh))],
          bottom: TabBar(
            labelColor: KivoraColors.primary,
            indicatorColor: KivoraColors.primary,
            unselectedLabelColor: KivoraColors.textSecondary,
            tabs: [
              for (final t in widget.tabs)
                Tab(text: _items == null ? t.label : '${t.label} (${items.where(t.include).length})'),
            ],
          ),
        ),
        body: _branchId == null
            ? const KivoraEmptyView(icon: Icons.apartment_outlined, title: 'No branch selected')
            : _error != null && _items == null
                ? KivoraErrorView(message: _error!, onRetry: _reload)
                : _items == null
                    ? const KivoraLoadingView()
                    : TabBarView(
                        children: [
                          for (final t in widget.tabs)
                            RefreshIndicator(
                              onRefresh: _reload,
                              child: Builder(builder: (context) {
                                final list = items.where(t.include).toList();
                                if (list.isEmpty) {
                                  return ListView(children: [
                                    const SizedBox(height: 100),
                                    KivoraEmptyView(
                                        icon: Icons.inbox_outlined, title: t.emptyTitle, message: t.emptyMessage),
                                  ]);
                                }
                                return ListView.separated(
                                  padding: const EdgeInsets.all(16),
                                  itemCount: list.length,
                                  separatorBuilder: (_, __) => const SizedBox(height: 12),
                                  itemBuilder: (context, i) => widget.itemBuilder(context, list[i], _reload),
                                );
                              }),
                            ),
                        ],
                      ),
      ),
    );
  }
}

/// Approve / Reject buttons that confirm, collect an optional note, run
/// [onDecide] and report success or the server's error.
class DecisionButtons extends StatefulWidget {
  final String subject;
  final Future<void> Function(String decision, String? note) onDecide;
  final Future<void> Function() onDone;
  final bool requireRejectNote;

  const DecisionButtons({
    super.key,
    required this.subject,
    required this.onDecide,
    required this.onDone,
    this.requireRejectNote = false,
  });

  @override
  State<DecisionButtons> createState() => _DecisionButtonsState();
}

class _DecisionButtonsState extends State<DecisionButtons> {
  bool _busy = false;

  Future<void> _decide(String decision) async {
    final approve = decision == 'approved';
    final note = await askKivoraReason(
      context,
      title: approve ? 'Approve ${widget.subject}?' : 'Reject ${widget.subject}?',
      hint: approve ? 'Add a note for the member (optional)' : 'Reason shown to the member',
      confirmLabel: approve ? 'Approve' : 'Reject',
      required: !approve && widget.requireRejectNote,
    );
    if (note == null) return;
    setState(() => _busy = true);
    try {
      await widget.onDecide(decision, note.isEmpty ? null : note);
      if (mounted) showKivoraSnack(context, approve ? 'Approved.' : 'Rejected.');
      await widget.onDone();
    } catch (e) {
      if (mounted) showKivoraSnack(context, kErrorText(e, 'Could not save the decision.'), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_busy) {
      return const Padding(
        padding: EdgeInsets.all(8),
        child: Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))),
      );
    }
    return Row(children: [
      Expanded(
        child: OutlinedButton(
          style: OutlinedButton.styleFrom(
            foregroundColor: KivoraColors.error,
            side: BorderSide(color: KivoraColors.error),
            padding: const EdgeInsets.symmetric(vertical: 12),
          ),
          onPressed: () => _decide('rejected'),
          child: Text(tr('Reject'), style: TextStyle(fontWeight: FontWeight.bold)),
        ),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: FilledButton(
          style: FilledButton.styleFrom(
              backgroundColor: KivoraColors.primary, padding: const EdgeInsets.symmetric(vertical: 12)),
          onPressed: () => _decide('approved'),
          child: Text(tr('Approve'), style: TextStyle(fontWeight: FontWeight.bold)),
        ),
      ),
    ]);
  }
}

/// Header row: avatar, name and a status pill (omitted while pending: the
/// tab already says so).
class RequesterHeader extends StatelessWidget {
  final String name;
  final String subtitle;
  final String status;
  const RequesterHeader({super.key, required this.name, required this.subtitle, required this.status});

  @override
  Widget build(BuildContext context) => Row(children: [
        KivoraAvatar(name: name, radius: 20),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(name, style: TextStyle(fontWeight: FontWeight.bold, color: KivoraColors.textPrimary)),
            Text(subtitle, style: TextStyle(fontSize: 12.5, color: KivoraColors.textSecondary)),
          ]),
        ),
        if (status != 'pending') KivoraStatusPill(status: status),
      ]);
}
