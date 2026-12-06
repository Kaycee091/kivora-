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
/// chose (left, center or right), with [actions] beside them. The actions are
/// measured first and the logo only gets the space that is left, so it never
/// covers a button; the bar grows with a larger logo.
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
        final logoSize = (p?.logoSize ?? 40).toDouble();
        final brand = Row(
          key: const Key('branch-header-brand'),
          mainAxisSize: MainAxisSize.min,
          children: [
            BranchLogo(size: logoSize),
            const SizedBox(width: 8),
            Flexible(
              child: Text(name,
                  overflow: TextOverflow.ellipsis,
                  maxLines: 1,
                  style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary)),
            ),
          ],
        );
        final acts = Row(mainAxisSize: MainAxisSize.min, children: actions);
        return SizedBox(
          height: logoSize > 40 ? logoSize + 8 : 48,
          child: CustomMultiChildLayout(
            delegate: _HeaderLayout(position),
            children: [
              LayoutId(id: _HeaderSlot.brand, child: brand),
              LayoutId(id: _HeaderSlot.actions, child: acts),
            ],
          ),
        );
      },
    );
  }
}

enum _HeaderSlot { brand, actions }

class _HeaderLayout extends MultiChildLayoutDelegate {
  _HeaderLayout(this.position);
  final String position;
  static const _gap = 8.0;

  @override
  void performLayout(Size size) {
    final acts = layoutChild(_HeaderSlot.actions, BoxConstraints.loose(size));
    final free = (size.width - acts.width - _gap).clamp(0.0, size.width);
    double dy(Size s) => (size.height - s.height) / 2;

    switch (position) {
      case 'right':
        // Actions on the left, brand on the right.
        positionChild(_HeaderSlot.actions, Offset(0, dy(acts)));
        final brand = layoutChild(_HeaderSlot.brand, BoxConstraints.loose(Size(free, size.height)));
        positionChild(_HeaderSlot.brand, Offset(size.width - brand.width, dy(brand)));
      case 'center':
        // Centred on the screen when it fits between equal margins,
        // otherwise centred in the space left of the actions.
        positionChild(_HeaderSlot.actions, Offset(size.width - acts.width, dy(acts)));
        final symmetric = (size.width - 2 * (acts.width + _gap)).clamp(0.0, size.width);
        final brand = layoutChild(_HeaderSlot.brand, BoxConstraints.loose(Size(free, size.height)));
        final x = brand.width <= symmetric ? (size.width - brand.width) / 2 : (free - brand.width) / 2;
        positionChild(
            _HeaderSlot.brand, Offset(x.clamp(0.0, free - brand.width < 0 ? 0.0 : free - brand.width), dy(brand)));
      default:
        positionChild(_HeaderSlot.actions, Offset(size.width - acts.width, dy(acts)));
        final brand = layoutChild(_HeaderSlot.brand, BoxConstraints.loose(Size(free, size.height)));
        positionChild(_HeaderSlot.brand, Offset(0, dy(brand)));
    }
  }

  @override
  bool shouldRelayout(_HeaderLayout old) => old.position != position;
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
            subtitle: Text(tr('Talk with everyone in your branch')),
            onTap: () {
              Navigator.of(ctx).pop();
              context.push('/chat');
            },
          ),
          ListTile(
            leading: Icon(Icons.campaign_outlined, color: KivoraColors.primary),
            title: Text(tr('Announcements'), style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Text(tr('News from your branch')),
            onTap: () {
              Navigator.of(ctx).pop();
              context.push(manager ? '/manager/announcements/new' : '/member/announcements');
            },
          ),
          const SizedBox(height: 8),
        ]),
      ),
    );
