import '../../../core/l10n/strings.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/services/branch_data_service.dart';
import '../../../core/services/kivora_service.dart';
import '../../../core/theme/kivora_theme.dart';
import '../../../core/widgets/announcement_card.dart';
import '../../../core/widgets/kivora_components.dart';
import '../../../core/widgets/kivora_states.dart';

/// Manager: compose an announcement for the branch and see recent ones.
/// Publishing inserts into `announcements`; a database trigger sends each
/// targeted member an in-app notification.
class SendAnnouncementScreen extends StatefulWidget {
  /// Pre-selected audience ('all', 'member' or 'manager').
  final String? audience;
  const SendAnnouncementScreen({super.key, this.audience});

  @override
  State<SendAnnouncementScreen> createState() => _SendAnnouncementScreenState();
}

class _SendAnnouncementScreenState extends State<SendAnnouncementScreen> {
  final _data = BranchDataService();
  final _title = TextEditingController();
  final _message = TextEditingController();
  late String _audience = kAnnouncementAudiences.containsKey(widget.audience) ? widget.audience! : 'all';
  String _category = 'general';
  String? _icon;
  bool _sending = false;

  @override
  void dispose() {
    _title.dispose();
    _message.dispose();
    super.dispose();
  }

  Future<void> _publish() async {
    final branchId = KivoraService().currentBranchId;
    if (branchId == null) {
      showKivoraSnack(context, 'Select a branch first.', error: true);
      return;
    }
    setState(() => _sending = true);
    try {
      await _data.postAnnouncement(
          branchId: branchId,
          title: _title.text,
          content: _message.text,
          targetRole: _audience,
          category: _category,
          icon: _icon);
      if (!mounted) return;
      _title.clear();
      _message.clear();
      setState(() => _icon = null);
      FocusScope.of(context).unfocus();
      showKivoraSnack(context, 'Announcement published to ${audienceLabel(_audience).toLowerCase()}.');
    } catch (e) {
      if (mounted) showKivoraSnack(context, kErrorText(e), error: true);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final branchId = KivoraService().currentBranchId;
    return Scaffold(
      backgroundColor: KivoraColors.background,
      appBar: kivoraAppBar(context, 'Announcements',
          onBack: () => context.canPop() ? context.pop() : context.go('/manager/dashboard')),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        KivoraCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr('New announcement'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            TextField(
              controller: _title,
              maxLength: 120,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(labelText: 'Title', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _message,
              minLines: 3,
              maxLines: 8,
              maxLength: 2000,
              decoration:
                  const InputDecoration(labelText: 'Message', alignLabelWithHint: true, border: OutlineInputBorder()),
            ),
            const SizedBox(height: 8),
            Text(tr('Category'), style: TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            Wrap(spacing: 8, runSpacing: 4, children: [
              for (final c in kAnnouncementCategories)
                ChoiceChip(
                  avatar: Icon(c.icon, size: 16, color: c.color()),
                  label: Text(c.label),
                  selected: _category == c.key,
                  onSelected: (_) => setState(() => _category = c.key),
                ),
            ]),
            const SizedBox(height: 12),
            Text(tr('Icon (optional)'), style: TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 4, children: [
              ChoiceChip(
                label: Text(tr('Category icon')),
                selected: _icon == null,
                onSelected: (_) => setState(() => _icon = null),
              ),
              for (final e in kAnnouncementEmoji)
                ChoiceChip(
                  label: Text(e, style: const TextStyle(fontSize: 18)),
                  selected: _icon == e,
                  onSelected: (_) => setState(() => _icon = e),
                ),
            ]),
            const SizedBox(height: 12),
            Text(tr('Audience'), style: TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            Wrap(spacing: 8, children: [
              for (final e in kAnnouncementAudiences.entries)
                ChoiceChip(
                  label: Text(e.value),
                  selected: _audience == e.key,
                  onSelected: (_) => setState(() => _audience = e.key),
                ),
            ]),
            const SizedBox(height: 16),
            KivoraButton(
              text: 'Publish',
              isLoading: _sending,
              onPressed: _sending || branchId == null ? null : _publish,
            ),
          ]),
        ),
        const SizedBox(height: 24),
        Text(tr('Recent announcements'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        const SizedBox(height: 10),
        if (branchId == null)
          const KivoraEmptyView(icon: Icons.apartment_outlined, title: 'No branch selected')
        else
          KivoraAsyncList<AnnouncementItem>(
            load: () => _data.fetchAnnouncements(branchId),
            refreshOn: _data,
            empty: const KivoraEmptyView(
              icon: Icons.campaign_outlined,
              title: 'No announcements yet',
              message: 'Announcements you publish appear here and in members\' notifications.',
            ),
            builder: (context, items, _) => Column(children: [
              for (final a in items)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: AnnouncementCard(item: a, onDelete: () => deleteAnnouncementWithConfirm(context, a)),
                ),
            ]),
          ),
      ]),
    );
  }
}
