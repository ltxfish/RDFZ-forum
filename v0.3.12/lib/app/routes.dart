import 'package:flutter/material.dart';

import 'package:tweaxy/app/slots.dart';
import 'package:tweaxy/widgets/motion/scene_motion.dart';

/// Route names + typed argument classes. Push with e.g.
///   Navigator.pushNamed(context, AppRoutes.post, arguments: PostArgs(id));
///   AppRoutes.openImage(context, ImageArgs(sources: [...], initial: 0));
class AppRoutes {
  static const String compose = '/compose';
  static const String post = '/post';
  static const String profile = '/profile';
  static const String search = '/search';
  static const String groups = '/groups';
  static const String groupDiscover = '/groups/discover';
  static const String group = '/group';
  static const String groupEdit = '/group/edit';
  static const String bookmarks = '/bookmarks';
  static const String settings = '/settings';
  static const String image = '/image';

  static Route<dynamic>? onGenerateRoute(RouteSettings s) {
    final a = s.arguments;
    switch (s.name) {
      case compose:
        // X: compose slides up full-screen.
        return ForumMaterialPageRoute<void>(
          settings: s,
          fullscreenDialog: true,
          builder: (c) =>
              Slots.composePage(c, a is ComposeArgs ? a : const ComposeArgs()),
        );
      case post:
        return ForumMaterialPageRoute<void>(
          settings: s,
          threadEntrance: true,
          builder: (c) => Slots.postDetailPage(c, a as PostArgs),
        );
      case profile:
        return _page(
          s,
          (c) =>
              Slots.profilePage(c, a is ProfileArgs ? a : const ProfileArgs()),
        );
      case search:
        return _page(
          s,
          (c) => Slots.searchPage(c, a is SearchArgs ? a : const SearchArgs()),
        );
      case groups:
        return _page(s, (c) => Slots.groupsPage(c));
      case groupDiscover:
        return _page(s, (c) => Slots.groupDiscoveryPage(c));
      case group:
        return _page(s, (c) => Slots.groupPage(c, a as GroupArgs));
      case groupEdit:
        return ForumMaterialPageRoute<void>(
          settings: s,
          fullscreenDialog: true,
          builder: (c) => Slots.groupEditPage(c, a is GroupArgs ? a : null),
        );
      case bookmarks:
        return _page(s, (c) => Slots.bookmarksPage(c));
      case settings:
        return _page(s, (c) => Slots.settingsPage(c));
      case image:
        return imageRoute(a as ImageArgs, s);
    }
    return null;
  }

  static Future<void> openImage(BuildContext context, ImageArgs args) =>
      Navigator.of(context).push<void>(imageRoute(args));

  /// Non-opaque fade so the feed stays visible behind while swiping to dismiss.
  static Route<void> imageRoute(ImageArgs args, [RouteSettings? s]) =>
      PageRouteBuilder<void>(
        settings: s ?? RouteSettings(name: image, arguments: args),
        opaque: false,
        barrierColor: Colors.transparent,
        transitionDuration: const Duration(milliseconds: 200),
        reverseTransitionDuration: const Duration(milliseconds: 180),
        pageBuilder: (c, _, __) => Slots.imageViewer(c, args),
        transitionsBuilder: (c, anim, _, child) =>
            FadeTransition(opacity: anim, child: child),
      );

  static ForumMaterialPageRoute<void> _page(RouteSettings s, WidgetBuilder b) =>
      ForumMaterialPageRoute<void>(settings: s, builder: b);
}

class ComposeArgs {
  const ComposeArgs({
    this.board,
    this.groupId,
    this.replyToPostId,
    this.quotePostId,
  });
  final String? board; // 全校 / 本班级 / 校园 / 社团
  final String? groupId;
  final String? replyToPostId;
  final String? quotePostId;
}

class PostArgs {
  const PostArgs(this.postId, {this.focusReply = false});
  final String postId;
  final bool focusReply;
}

class ProfileArgs {
  const ProfileArgs({this.handle}); // null = me (@rdfzer)
  final String? handle;
}

class SearchArgs {
  const SearchArgs({this.query});
  final String? query;
}

class GroupArgs {
  const GroupArgs(this.groupId);
  final String groupId;
}

/// [sources]: 'asset:assets/campus.jpg' or an absolute file path from the
/// `campus.local` photo channel. [heroTags] optional, same length.
class ImageArgs {
  const ImageArgs({required this.sources, this.initial = 0, this.heroTags});
  final List<String> sources;
  final int initial;
  final List<Object>? heroTags;
}
