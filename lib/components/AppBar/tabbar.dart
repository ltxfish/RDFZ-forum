// Feed tabs, adapted from TweaXy's components/AppBar/tabbar.dart (MIT).
//
// Exact from snapshot: class `CustomTabBar`; tab labels '为你推荐', '正在关注'.
// Styling is inferred.

import 'package:flutter/material.dart';

class CustomTabBar extends StatelessWidget implements PreferredSizeWidget {
  const CustomTabBar({super.key, this.controller});

  final TabController? controller;

  @override
  Size get preferredSize => const Size.fromHeight(48);

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: Color(0xFF2F3336), width: 0.5)),
      ),
      child: TabBar(
        controller: controller,
        indicatorSize: TabBarIndicatorSize.label,
        indicatorColor: const Color(0xFF1D9BF0),
        indicatorWeight: 4,
        labelColor: Colors.white,
        unselectedLabelColor: const Color(0xFF71767B),
        labelStyle: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700, fontSize: 15),
        dividerColor: Colors.transparent,
        tabs: const [
          Tab(text: '为你推荐'),
          Tab(text: '正在关注'),
        ],
      ),
    );
  }
}
