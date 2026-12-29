import 'dart:async';

import 'package:flutter/material.dart';
import 'package:tweaxy/data/campus_identity.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/motion/motion_text_field.dart';
import 'package:tweaxy/widgets/motion/pull_motion_scope.dart';
import 'package:tweaxy/widgets/motion/refresh_motion.dart';
import 'package:tweaxy/widgets/motion/send_result_feedback.dart';
import 'package:tweaxy/widgets/motion/scene_motion.dart';
import 'package:tweaxy/widgets/motion/shell_motion.dart';
import 'package:tweaxy/widgets/visual/campus_identity_badge.dart';

import 'campus_backend.dart';

typedef CampusProfileImageBuilder =
    Widget Function(BuildContext context, String mediaId, BoxFit fit);
typedef CampusProfileImagePicker =
    Future<String?> Function(BuildContext context, String purpose);

class CampusProfileProjection {
  const CampusProfileProjection({
    required this.id,
    required this.name,
    required this.handle,
    required this.bio,
    required this.revision,
    required this.canEdit,
    required this.role,
    this.avatarId,
    this.coverId,
    this.followers,
    this.following,
  });
  final String id, name, handle, bio;
  final int revision;
  final bool canEdit;
  final CampusVerifiedRole? role;
  final String? avatarId, coverId;
  final int? followers, following;
  static CampusProfileProjection parse(
    Map<String, Object?> data,
    String expectedId,
  ) {
    final p = data['profile'];
    if (p is! Map)
      throw const CampusApiFailure(CampusFailureKind.invalidResponse);
    final id = p['id'],
        name = p['name'],
        handle = p['handle'],
        bio = p['bio'],
        revision = p['revision'],
        permissions = p['permissions'];
    if (id != expectedId ||
        name is! String ||
        name.trim().isEmpty ||
        handle is! String ||
        handle.isEmpty ||
        bio is! String ||
        revision is! int ||
        revision < 0 ||
        permissions is! Map ||
        permissions['edit'] is! bool) {
      throw const CampusApiFailure(CampusFailureKind.invalidResponse);
    }
    String? media(String key) {
      final value = p[key];
      if (value == null) return null;
      if (value is! String || value.isEmpty || value.length > 256)
        throw const CampusApiFailure(CampusFailureKind.invalidResponse);
      return value;
    }

    int? count(String key) {
      final value = p['counts'] is Map ? (p['counts'] as Map)[key] : null;
      if (value == null) return null;
      if (value is! int || value < 0)
        throw const CampusApiFailure(CampusFailureKind.invalidResponse);
      return value;
    }

    final role = switch (p['role']) {
      'student' => CampusVerifiedRole.student,
      'teacher' => CampusVerifiedRole.teacher,
      'schoolLeader' => CampusVerifiedRole.schoolLeader,
      _ => null,
    };
    return CampusProfileProjection(
      id: expectedId,
      name: name,
      handle: handle,
      bio: bio,
      revision: revision,
      canEdit: permissions['edit'] == true,
      role: role,
      avatarId: media('avatarMediaId'),
      coverId: media('coverMediaId'),
      followers: count('followers'),
      following: count('following'),
    );
  }
}

class CampusOnlineProfilePage extends StatefulWidget {
  const CampusOnlineProfilePage({
    super.key,
    required this.session,
    required this.memberId,
    this.embedded = false,
    this.imageBuilder,
    this.pickImage,
    this.followBuilder,
    this.onMessage,
    this.onEditorClosed,
    this.postsBuilder,
  });
  final CampusSessionController session;
  final String memberId;
  final bool embedded;
  final CampusProfileImageBuilder? imageBuilder;
  final CampusProfileImagePicker? pickImage;
  final VoidCallback? onMessage, onEditorClosed;
  final Widget Function(BuildContext, Map<String, Object?>)? followBuilder;
  final Widget Function(BuildContext, String)? postsBuilder;
  @override
  State<CampusOnlineProfilePage> createState() =>
      _CampusOnlineProfilePageState();
}

class _CampusOnlineProfilePageState extends State<CampusOnlineProfilePage> {
  CampusCancellation? _cancel;
  CampusProfileProjection? _profile;
  Map<String, Object?>? _raw;
  bool _loading = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load({bool propagate = false}) async {
    _cancel?.cancel();
    final signal = CampusCancellation();
    _cancel = signal;
    final epoch = widget.session.epoch;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await widget.session.request(
        CampusOperation.profile,
        resourceId: widget.memberId,
        cancellation: signal,
      );
      final profile = CampusProfileProjection.parse(data, widget.memberId);
      if (mounted && !signal.isCancelled && widget.session.isCurrent(epoch))
        setState(() {
          _profile = profile;
          _raw = data;
        });
    } on CampusApiFailure catch (error) {
      if (mounted && !signal.isCancelled && widget.session.isCurrent(epoch))
        setState(() {
          _error = error.message;
          // Permission revocations immediately redact the prior projection.
          if (error.kind == CampusFailureKind.forbidden) {
            _profile = null;
            _raw = null;
          }
        });
      if (propagate) rethrow;
    } finally {
      if (mounted && identical(signal, _cancel))
        setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _cancel?.cancel();
    super.dispose();
  }

  Widget _image(
    BuildContext context,
    String? ref,
    BoxFit fit,
    Widget otherwise,
  ) => ref == null || widget.imageBuilder == null
      ? otherwise
      : widget.imageBuilder!(context, ref, fit);
  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    final profile = _profile;
    final same = widget.memberId == widget.session.session?.memberId;
    final body = XPullToRefresh(
      onRefresh: () => _load(propagate: true),
      child: Builder(
        builder: (context) => ListView(
          physics: PullPocketPhysics(
            parent: const AlwaysScrollableScrollPhysics(),
            consumeReverse: PullMotionScope.scopeOf(context)?.consumeReverse,
          ),
          children: [
            if (_loading) const LinearProgressIndicator(minHeight: 2),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.all(20),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _error!,
                        style: TextStyle(color: p.secondaryText),
                      ),
                    ),
                    TextButton(onPressed: _load, child: const Text('重试')),
                  ],
                ),
              ),
            if (profile != null) ...[
              if (profile.coverId != null)
                AspectRatio(
                  aspectRatio: 2.7,
                  child: _image(
                    context,
                    profile.coverId,
                    BoxFit.cover,
                    ColoredBox(color: p.raisedSurface),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 18, 18, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        ClipOval(
                          child: SizedBox(
                            width: 76,
                            height: 76,
                            child: _image(
                              context,
                              profile.avatarId,
                              BoxFit.cover,
                              ColoredBox(
                                color: p.raisedSurface,
                                child: Icon(
                                  Icons.person_outline,
                                  size: 34,
                                  color: p.secondaryText,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const Spacer(),
                        if (same && profile.canEdit)
                          ShellContact(
                            radius: 18,
                            feedbackInsets: const EdgeInsets.symmetric(
                              vertical: 5,
                            ),
                            scale: 1,
                            child: OutlinedButton(
                              onPressed: () async {
                                final result = await Navigator.of(context)
                                    .push<CampusProfileProjection>(
                                      ForumMaterialPageRoute<
                                        CampusProfileProjection
                                      >(
                                        builder: (_) => _CampusProfileEditor(
                                          session: widget.session,
                                          profile: profile,
                                          imageBuilder: widget.imageBuilder,
                                          pickImage: widget.pickImage,
                                          onClosed: widget.onEditorClosed,
                                        ),
                                      ),
                                    );
                                if (result != null && mounted) {
                                  setState(() => _profile = result);
                                  unawaited(_load());
                                }
                              },
                              style: OutlinedButton.styleFrom(
                                shape: const StadiumBorder(),
                                minimumSize: const Size(100, 48),
                                foregroundColor: p.primaryText,
                              ),
                              child: const Text('编辑资料'),
                            ),
                          ),
                        if (!same && widget.onMessage != null)
                          ShellContact(
                            radius: 18,
                            feedbackSize: const Size.square(36),
                            scale: 1,
                            child: IconButton(
                              tooltip: "私信",
                              onPressed: widget.onMessage,
                              splashColor: Colors.transparent,
                              highlightColor: Colors.transparent,
                              icon: const Icon(Icons.mail_outline),
                            ),
                          ),
                        if (!same &&
                            widget.followBuilder != null &&
                            _raw != null)
                          widget.followBuilder!(context, _raw!),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          profile.name,
                          style: TextStyle(
                            fontSize: 24,
                            color: p.primaryText,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        CampusIdentityBadge(
                          authorId: profile.id,
                          verifiedRole: profile.role,
                          showLabel: true,
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '@${profile.handle}',
                      style: TextStyle(color: p.secondaryText),
                    ),
                    if (profile.bio.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(
                          profile.bio,
                          style: TextStyle(fontSize: 16, color: p.primaryText),
                        ),
                      ),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 22,
                      children: [
                        if (profile.following != null)
                          Text(
                            '${profile.following} 关注',
                            style: TextStyle(color: p.primaryText),
                          ),
                        if (profile.followers != null)
                          Text(
                            '${profile.followers} 关注者',
                            style: TextStyle(color: p.primaryText),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              Divider(height: .5, color: p.divider),
              // Profile posts remain a separately authorized feed route. Do not
              // request or retain it inside a profile that has been revoked.
              if (widget.postsBuilder != null)
                TextButton(
                  onPressed: () => Navigator.of(context).push(
                    ForumMaterialPageRoute<void>(
                      builder: (context) => Scaffold(
                        appBar: AppBar(title: Text(profile.name)),
                        body: widget.postsBuilder!(context, profile.id),
                      ),
                    ),
                  ),
                  child: const Text('查看帖子'),
                ),
            ],
          ],
        ),
      ),
    );
    return widget.embedded
        ? body
        : Scaffold(
            appBar: AppBar(title: const Text('个人资料')),
            body: body,
          );
  }
}

class _CampusProfileEditor extends StatefulWidget {
  const _CampusProfileEditor({
    required this.session,
    required this.profile,
    this.imageBuilder,
    this.pickImage,
    this.onClosed,
  });
  final CampusSessionController session;
  final CampusProfileProjection profile;
  final VoidCallback? onClosed;
  final CampusProfileImageBuilder? imageBuilder;
  final CampusProfileImagePicker? pickImage;
  @override
  State<_CampusProfileEditor> createState() => _CampusProfileEditorState();
}

class _CampusProfileEditorState extends State<_CampusProfileEditor> {
  final _nameFocus = FocusNode(), _bioFocus = FocusNode();
  late final TextEditingController _name = TextEditingController(
    text: widget.profile.name,
  );
  late final TextEditingController _bio = TextEditingController(
    text: widget.profile.bio,
  );
  String? _avatar, _cover, _error, _mutation;
  bool _busy = false, _picking = false;
  CampusCancellation? _cancel;
  @override
  void initState() {
    super.initState();
    _avatar = widget.profile.avatarId;
    _cover = widget.profile.coverId;
  }

  Future<void> _pick(bool avatar) async {
    if (_busy || _picking || widget.pickImage == null) return;
    final epoch = widget.session.epoch;
    setState(() => _picking = true);
    try {
      final ref = await widget.pickImage!(context, avatar ? 'avatar' : 'cover');
      if (ref != null && mounted && widget.session.isCurrent(epoch))
        setState(() {
          if (avatar) {
            _avatar = ref;
          } else {
            _cover = ref;
          }
          _mutation = null;
        });
    } on CampusApiFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _save() async {
    if (_busy || _picking || _name.text.trim().isEmpty) return;
    final signal = CampusCancellation();
    _cancel = signal;
    final epoch = widget.session.epoch;
    final outcome = SendOutcomeHandle.begin(context, message: '正在加载');
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final data = await widget.session.request(
        CampusOperation.updateProfile,
        body: {
          'revision': widget.profile.revision,
          'name': _name.text.trim(),
          'bio': _bio.text,
          'avatarMediaId': _avatar,
          'coverMediaId': _cover,
        },
        mutationId: _mutation ??= newCampusMutationId(),
        cancellation: signal,
      );
      final updated = CampusProfileProjection.parse(data, widget.profile.id);
      if (!mounted || signal.isCancelled || !widget.session.isCurrent(epoch))
        return;
      if (updated.revision <= widget.profile.revision ||
          data['accepted'] != true)
        throw const CampusApiFailure(CampusFailureKind.invalidResponse);
      if (outcome?.completeAndPop(context, updated, '保存成功') != true && mounted)
        Navigator.of(context).pop(updated);
    } on CampusApiFailure catch (error) {
      if (mounted && !signal.isCancelled && widget.session.isCurrent(epoch)) {
        outcome?.fail('保存失败');
        setState(() => _error = error.message);
      } else {
        outcome?.dismiss();
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _cancel?.cancel();
    widget.onClosed?.call();
    _nameFocus.dispose();
    _bioFocus.dispose();
    _name.dispose();
    _bio.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('编辑资料'),
        actions: [
          TextButton(
            onPressed: _busy || _picking ? null : _save,
            child: Text(_busy ? '正在加载' : '保存'),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            if (widget.pickImage != null) ...[
              AspectRatio(
                aspectRatio: 2.7,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: _cover != null && widget.imageBuilder != null
                          ? widget.imageBuilder!(context, _cover!, BoxFit.cover)
                          : ColoredBox(color: p.raisedSurface),
                    ),
                    Positioned(
                      right: 5,
                      bottom: 5,
                      child: IconButton.filledTonal(
                        tooltip: '更换封面',
                        onPressed: () => _pick(false),
                        icon: const Icon(Icons.photo_camera_outlined, size: 20),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerLeft,
                child: Stack(
                  children: [
                    ClipOval(
                      child: SizedBox(
                        width: 78,
                        height: 78,
                        child: _avatar != null && widget.imageBuilder != null
                            ? widget.imageBuilder!(
                                context,
                                _avatar!,
                                BoxFit.cover,
                              )
                            : ColoredBox(
                                color: p.raisedSurface,
                                child: const Icon(
                                  Icons.person_outline,
                                  size: 34,
                                ),
                              ),
                      ),
                    ),
                    Positioned(
                      right: 0,
                      bottom: 0,
                      child: IconButton.filledTonal(
                        tooltip: '更换头像',
                        onPressed: () => _pick(true),
                        icon: const Icon(Icons.photo_camera_outlined, size: 20),
                      ),
                    ),
                  ],
                ),
              ),
              Wrap(
                children: [
                  if (_avatar != null)
                    TextButton(
                      onPressed: _busy || _picking
                          ? null
                          : () => setState(() {
                              _avatar = null;
                              _mutation = null;
                            }),
                      child: const Text('恢复默认头像'),
                    ),
                  if (_cover != null)
                    TextButton(
                      onPressed: _busy || _picking
                          ? null
                          : () => setState(() {
                              _cover = null;
                              _mutation = null;
                            }),
                      child: const Text('移除封面'),
                    ),
                ],
              ),
            ],
            _field('昵称', _name, 1, 40),
            const SizedBox(height: 18),
            _field('简介', _bio, 4, 160),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: Text(_error!, style: TextStyle(color: p.secondaryText)),
              ),
          ],
        ),
      ),
    );
  }

  Widget _field(
    String label,
    TextEditingController controller,
    int maxLines,
    int maxLength,
  ) {
    final p = CampusPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: 13, color: p.secondaryText)),
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: MotionTextField(
            controller: controller,
            focusNode: identical(controller, _name) ? _nameFocus : _bioFocus,
            enabled: !_busy && !_picking,
            minLines: 1,
            maxLines: maxLines,
            maxLength: maxLength,
            onChanged: (_) {
              _mutation = null;
            },
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w400,
              color: p.primaryText,
              fontFamily: kXFont,
              fontFamilyFallback: kXFontFallback,
            ),
            decoration: InputDecoration(
              isDense: true,
              filled: false,
              counterText: '',
              contentPadding: const EdgeInsets.symmetric(vertical: 5),
              enabledBorder: UnderlineInputBorder(
                borderSide: BorderSide(color: p.divider),
              ),
              focusedBorder: UnderlineInputBorder(
                borderSide: BorderSide(color: p.schoolAccent),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
