// Top app bar, adapted from TweaXy's components/AppBar/appbar.dart (MIT).
//
// Exact from snapshot: class `ApplicationBar`; keys 'appbar_user_icon',
// 'appbar_icon_refresh'; strings '打开个人菜单', '人大附中论坛 · 回到顶部'.
// Structure is inferred.

import 'package:flutter/material.dart';

import '../../brand.dart';
import '../HomePage/Tweet/tweet.dart';

class ApplicationBar extends StatelessWidget implements PreferredSizeWidget {
  const ApplicationBar({
    super.key,
    required this.userName,
    this.onUserTap,
    this.onLogoTap,
    this.onRefresh,
    this.bottom,
  });

  final String userName;
  final VoidCallback? onUserTap;

  /// Tapping the logo scrolls the feed back to the top.
  final VoidCallback? onLogoTap;
  final VoidCallback? onRefresh;
  final PreferredSizeWidget? bottom;

  @override
  Size get preferredSize =>
      Size.fromHeight(kToolbarHeight + (bottom?.preferredSize.height ?? 0));

  @override
  Widget build(BuildContext context) {
    return AppBar(
      backgroundColor: Colors.black.withValues(alpha: 0.92),
      centerTitle: true,
      leading: Padding(
        padding: const EdgeInsets.all(10),
        child: Semantics(
          button: true,
          label: '打开个人菜单',
          child: InkWell(
            key: const ValueKey('appbar_user_icon'),
            customBorder: const CircleBorder(),
            onTap: onUserTap,
            child: Avatar(name: userName, radius: 16),
          ),
        ),
      ),
      title: Tooltip(
        message: '人大附中论坛 · 回到顶部',
        child: InkWell(
          onTap: onLogoTap,
          child: const BrandMark(size: 34),
        ),
      ),
      actions: [
        IconButton(
          key: const ValueKey('appbar_icon_refresh'),
          icon: const Icon(Icons.refresh),
          onPressed: onRefresh,
        ),
      ],
      bottom: bottom,
    );
  }
}
