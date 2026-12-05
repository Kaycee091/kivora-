import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../l10n/strings.dart';
import '../services/branch_profile_service.dart';
import '../services/kivora_service.dart';
import '../theme/kivora_theme.dart';

/// The branch logo (or the Kivora mark when the branch has none).
class BranchLogo extends StatelessWidget {
  final double size;
  const BranchLogo({super.key, this.size = 34});

  @override
  Widget build(BuildContext context) {
    final url = BranchProfileService().current?.logoUrl;
    final fallback = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: KivoraColors.primary, borderRadius: BorderRadius.circular(size * 0.3)),
      child: Center(
        child: Text('K', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: size * 0.58)),
      ),
    );
    if (url == null || !url.startsWith('http')) return fallback;
    return ClipRRect(
      borderRadius: BorderRadius.circular(size * 0.3),
      child: CachedNetworkImage(
        imageUrl: url,
        width: size,
        height: size,
        fit: BoxFit.cover,
        placeholder: (_, __) => fallback,
        errorWidget: (_, __, ___) => fallback,
      ),
    );
  }
}

/// Top bar of the home screens: branch logo and name placed where the branch
/// chose (left, center or right), with [actions] on the opposite side.
class BranchHeader extends StatelessWidget {
  final List<Widget> actions;
  const BranchHeader({super.key, this.actions = const []});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: BranchProfileService(),
      builder: (context, _) {
        final p = BranchProfileService().current;
        final name = p?.shownName ?? KivoraService().currentBranch?.name ?? 'Kivora';
        final position = p?.logoPosition ?? 'left';
        final brand = Row(mainAxisSize: MainAxisSize.min, children: [
          const BranchLogo(),
          const SizedBox(width: 8),
          Flexible(
            child: Text(name,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary)),
          ),
        ]);
        final acts = Row(mainAxisSize: MainAxisSize.min, children: actions);
        return SizedBox(
          height: 48,
          child: switch (position) {
            'center' => Stack(alignment: Alignment.center, children: [
                Padding(padding: const EdgeInsets.symmetric(horizontal: 96), child: brand),
                Align(alignment: Alignment.centerRight, child: acts),
              ]),
            'right' => Row(children: [
                acts,
                const Spacer(),
                Flexible(flex: 4, child: brand),
              ]),
            _ => Row(children: [
                Flexible(flex: 4, child: brand),
                const Spacer(),
                acts,
              ]),
          },
        );
      },
    );
  }
}

/// The home message icon: only branch chat and announcements.
Future<void> showMessagesMenu(BuildContext context, {required bool manager}) => showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: Icon(Icons.forum_outlined, color: KivoraColors.primary),
            title: Text(tr('Branch chat'), style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: const Text('Talk with everyone in your branch'),
            onTap: () {
              Navigator.of(ctx).pop();
              context.push('/chat');
            },
          ),
          ListTile(
            leading: Icon(Icons.campaign_outlined, color: KivoraColors.primary),
            title: Text(tr('Announcements'), style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: const Text('News from your branch'),
            onTap: () {
              Navigator.of(ctx).pop();
              context.push(manager ? '/manager/announcements/new' : '/member/announcements');
            },
          ),
          const SizedBox(height: 8),
        ]),
      ),
    );
