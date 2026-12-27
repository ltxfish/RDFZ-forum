import 'dart:math' as math;
import 'dart:async';
import 'package:tweaxy/backend/campus_backend.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:tweaxy/brand/rdfz_mark.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/motion/scene_motion.dart';
import 'package:tweaxy/widgets/motion/motion_text_field.dart';
import 'package:tweaxy/widgets/motion/shell_motion.dart';
import 'package:tweaxy/widgets/motion/theme_reveal.dart';

/// A unified campus sign-in entry. This release has no SMS or identity
/// service. The fields are an entirely local, transient form preview; values
/// are never passed to navigation, storage, logs, or network. In particular,
/// no role selector or name/number inference exists here, and the offline
/// action establishes no verified role or permission.
class CampusSignInPage extends StatefulWidget {
  const CampusSignInPage({
    super.key,
    required this.onLocalExperience,
    this.onBack,
    this.onThemeToggle,
    this.localActionLabel = '进入本机体验',
    this.localPreferenceError,
    this.onRetryLocalPreference,
    this.remote,
    this.onServiceSettings,
  });

  final VoidCallback onLocalExperience;
  final VoidCallback? onBack;
  final ValueChanged<Offset>? onThemeToggle;
  final String localActionLabel;
  final String? localPreferenceError;
  final VoidCallback? onRetryLocalPreference;

  /// Null only in an explicitly constructed development fixture.
  final CampusSessionController? remote;
  final VoidCallback? onServiceSettings;

  @override
  State<CampusSignInPage> createState() => _CampusSignInPageState();
}

enum _Feedback { offline, smsUnavailable, signInUnavailable }

class _CampusSignInPageState extends State<CampusSignInPage> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _code = TextEditingController();
  final _nameFocus = FocusNode();
  final _phoneFocus = FocusNode();
  final _codeFocus = FocusNode();
  final _themeTarget = GlobalKey();

  String? _nameError, _phoneError, _codeError;
  _Feedback _feedback = _Feedback.offline;
  bool _leaving = false;
  bool _busy = false;
  String? _remoteStatus, _challengeId, _challengePhone;
  String? _smsMutationId, _verifyMutationId;
  CampusCancellation? _network;
  Timer? _retryTimer;
  int _retrySeconds = 0;
  bool get _configured => widget.remote?.backend.configured ?? true;
  bool get _canEdit => !_busy && _configured;
  String get _normalizedPhone => _phone.text.replaceAll(RegExp(r'[\s-]'), '');

  // This is only a generic input-shape check. No phone number can confer
  // identity or access; only a future trusted service can match an account.
  bool get _phoneShape {
    final compact = _phone.text.replaceAll(RegExp(r'[\s-]'), '');
    return RegExp(r'^\+?[0-9]{6,15}$').hasMatch(compact);
  }

  String get _status => switch (_feedback) {
    _Feedback.offline => '',
    _Feedback.smsUnavailable => '身份服务未连接，短信未发送。',
    _Feedback.signInUnavailable => '身份服务未连接，无法验证或登录。',
  };

  void _resetFeedback() {
    _feedback = _Feedback.offline;
    _remoteStatus = null;
    _verifyMutationId = null;
  }

  void _requestSms() {
    if (widget.remote != null) {
      unawaited(_requestRemoteSms());
      return;
    }
    setState(() {
      _phoneError = _phoneShape ? null : '请输入有效格式的手机号';
      _feedback = _phoneError == null
          ? _Feedback.smsUnavailable
          : _Feedback.offline;
    });
    if (_phoneError != null) _phoneFocus.requestFocus();
    // No gateway here, so no fake countdown, request, generated code,
    // simulated success, network call or identity side effect.
  }

  void _signIn() {
    if (widget.remote != null) {
      unawaited(_verifyRemote());
      return;
    }
    setState(() {
      _nameError = _name.text.trim().isEmpty ? '请输入姓名' : null;
      _phoneError = _phoneShape ? null : '请输入有效格式的手机号';
      _codeError = _code.text.trim().isEmpty ? '请输入短信验证码' : null;
      _feedback =
          _nameError == null && _phoneError == null && _codeError == null
          ? _Feedback.signInUnavailable
          : _Feedback.offline;
    });
    if (_nameError != null) {
      _nameFocus.requestFocus();
    } else if (_phoneError != null) {
      _phoneFocus.requestFocus();
    } else if (_codeError != null) {
      _codeFocus.requestFocus();
    } else {
      FocusManager.instance.primaryFocus?.unfocus();
    }
  }

  Future<void> _requestRemoteSms() async {
    final remote = widget.remote!;
    if (_busy || _retrySeconds > 0 || !_configured) return;
    if (!_phoneShape) {
      setState(() => _phoneError = '请输入有效格式的手机号');
      _phoneFocus.requestFocus();
      return;
    }
    final phone = _normalizedPhone;
    final signal = CampusCancellation();
    _network = signal;
    final mutation = _smsMutationId ??= newCampusMutationId();
    setState(() {
      _busy = true;
      _remoteStatus = '正在加载';
      _phoneError = null;
    });
    try {
      final data = await remote.requestOtp(
        phone,
        mutationId: mutation,
        cancellation: signal,
      );
      if (!mounted || signal.isCancelled) return;
      _challengeId = data['challengeId'] as String;
      _challengePhone = phone;
      _smsMutationId = null;
      final retry = data['retryAfterSeconds'];
      _retrySeconds = retry is int ? retry.clamp(0, 600) : 0;
      _retryTimer?.cancel();
      if (_retrySeconds > 0)
        _retryTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
          if (!mounted || _retrySeconds <= 1) {
            timer.cancel();
            if (mounted) setState(() => _retrySeconds = 0);
          } else
            setState(() => _retrySeconds--);
        });
      setState(() => _remoteStatus = '验证码请求已受理');
      _codeFocus.requestFocus();
    } on CampusApiFailure catch (error) {
      if (mounted && !signal.isCancelled)
        setState(() => _remoteStatus = error.message);
    } finally {
      if (mounted && identical(_network, signal)) setState(() => _busy = false);
    }
  }

  Future<void> _verifyRemote() async {
    final remote = widget.remote!;
    if (_busy || !_configured) return;
    setState(() {
      _nameError = _name.text.trim().isEmpty ? '请输入姓名' : null;
      _phoneError = _phoneShape ? null : '请输入有效格式的手机号';
      _codeError = _code.text.trim().isEmpty ? '请输入短信验证码' : null;
      _remoteStatus = null;
    });
    if (_nameError != null) {
      _nameFocus.requestFocus();
      return;
    }
    if (_phoneError != null) {
      _phoneFocus.requestFocus();
      return;
    }
    if (_challengeId == null || _challengePhone != _normalizedPhone) {
      setState(() => _remoteStatus = '请先获取验证码');
      _phoneFocus.requestFocus();
      return;
    }
    if (_codeError != null) {
      _codeFocus.requestFocus();
      return;
    }
    // Nothing persists the phone, OTP or name; an authenticated member
    // identifier and role must come from the service's verified response.
    FocusManager.instance.primaryFocus?.unfocus();
    final signal = CampusCancellation();
    _network = signal;
    final mutation = _verifyMutationId ??= newCampusMutationId();
    setState(() {
      _busy = true;
      _remoteStatus = '正在加载';
    });
    try {
      await remote.verifyOtp(
        name: _name.text.trim(),
        phone: _normalizedPhone,
        code: _code.text.trim(),
        challengeId: _challengeId!,
        mutationId: mutation,
        cancellation: signal,
      );
      if (mounted && !signal.isCancelled) {
        _name.clear();
        _phone.clear();
        _code.clear();
      }
    } on CampusApiFailure catch (error) {
      if (mounted && !signal.isCancelled)
        setState(() => _remoteStatus = error.message);
    } finally {
      if (mounted && identical(_network, signal)) setState(() => _busy = false);
    }
  }

  void _leave(VoidCallback action) {
    if (_leaving) return;
    _leaving = true;
    _network?.cancel();
    _retryTimer?.cancel();
    FocusManager.instance.primaryFocus?.unfocus();
    _name.clear();
    _phone.clear();
    _code.clear();
    action();
  }

  void _toggleTheme() {
    final box = _themeTarget.currentContext?.findRenderObject();
    if (box is RenderBox) {
      widget.onThemeToggle?.call(
        box.localToGlobal(box.size.center(Offset.zero)),
      );
    }
  }

  @override
  void dispose() {
    _network?.cancel();
    _retryTimer?.cancel();
    _name.dispose();
    _phone.dispose();
    _code.dispose();
    _nameFocus.dispose();
    _phoneFocus.dispose();
    _codeFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    final reduced = MediaQuery.disableAnimationsOf(context);
    final largeText = MediaQuery.textScalerOf(context).scale(16) > 22;
    final status = widget.remote == null ? _status : (_remoteStatus ?? '');
    final feedback = status.isEmpty
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Semantics(
              liveRegion: true,
              child: Text(
                status,
                key: const Key('campus-sign-in-feedback'),
                style: TextStyle(fontSize: 14, color: p.primaryText),
              ),
            ),
          );
    return SensitiveThemeSurface(
      child: Scaffold(
        key: const Key('campus-sign-in'),
        resizeToAvoidBottomInset: true,
        backgroundColor: p.background,
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, limits) => SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: math.max(
                      0.0,
                      math.min(limits.maxWidth - 48, 432.0),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // The top action bar keeps a genuine 48dp target and
                      // doesn't duplicate the title or introduce a new theme.
                      Row(
                        children: [
                          if (widget.onBack != null)
                            ShellContact(
                              radius: 18,
                              feedbackSize: const Size.square(36),
                              scale: 1,
                              child: IconButton(
                                key: const Key('campus-sign-in-back'),
                                tooltip: '返回',
                                splashColor: Colors.transparent,
                                highlightColor: Colors.transparent,
                                onPressed: () => _leave(widget.onBack!),
                                icon: const Icon(Icons.arrow_back),
                              ),
                            ),
                          const Spacer(),
                          if (widget.onThemeToggle != null)
                            ShellContact(
                              radius: 18,
                              feedbackSize: const Size.square(36),
                              scale: 1,
                              child: IconButton(
                                key: const Key('campus-sign-in-theme'),
                                onPressed: _toggleTheme,
                                tooltip: '切换显示主题',
                                splashColor: Colors.transparent,
                                highlightColor: Colors.transparent,
                                icon: SizedBox(
                                  key: _themeTarget,
                                  child: reduced
                                      ? Icon(
                                          p.isDark
                                              ? Icons.light_mode_outlined
                                              : Icons.dark_mode_outlined,
                                        )
                                      : AnimatedSwitcher(
                                          duration: const Duration(
                                            milliseconds: 180,
                                          ),
                                          switchInCurve: SceneMotion.snap,
                                          switchOutCurve: Curves.easeIn,
                                          transitionBuilder:
                                              (child, animation) =>
                                                  FadeTransition(
                                                    opacity: animation,
                                                    child: ScaleTransition(
                                                      scale: Tween(
                                                        begin: .78,
                                                        end: 1.0,
                                                      ).animate(animation),
                                                      child: child,
                                                    ),
                                                  ),
                                          child: Icon(
                                            p.isDark
                                                ? Icons.light_mode_outlined
                                                : Icons.dark_mode_outlined,
                                            key: ValueKey(p.isDark),
                                          ),
                                        ),
                                ),
                              ),
                            ),
                        ],
                      ),
                      SizedBox(
                        height: largeText
                            ? 8
                            : (limits.maxHeight > 760 ? 38 : 18),
                      ),
                      Row(
                        children: [
                          ExcludeSemantics(
                            child: CustomPaint(
                              size: const Size(29, 26),
                              painter: RdfzMarkPainter(
                                color: p.primaryText,
                                markWidth: 23,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              '人大附中论坛',
                              style: Theme.of(context).textTheme.titleMedium
                                  ?.copyWith(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w500,
                                    color: p.primaryText,
                                  ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Text(
                        '登录校园社区',
                        style: Theme.of(context).textTheme.headlineMedium
                            ?.copyWith(
                              fontSize: 28,
                              fontWeight: FontWeight.w600,
                              height: 1.15,
                              color: p.primaryText,
                            ),
                      ),
                      const SizedBox(height: 8),
                      if (widget.remote == null)
                        Text(
                          '身份由后端自动核验匹配',
                          style: TextStyle(
                            fontSize: 15,
                            color: p.secondaryText,
                            fontWeight: FontWeight.w400,
                          ),
                        ),
                      const SizedBox(height: 16),
                      // The offline limitation is present before any input,
                      // not just after a user has entered a real identifier.
                      if (widget.remote == null)
                        Text(
                          '本机表单演示，未接入身份服务。请勿填写真实个人信息。',
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.5,
                            color: p.secondaryText,
                          ),
                        ),
                      if (widget.remote != null && !_configured)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 16),
                          child: Text(
                            '服务暂不可用',
                            style: TextStyle(color: p.secondaryText),
                          ),
                        ),
                      const SizedBox(height: 12),
                      _field(
                        key: const Key('campus-sign-in-name'),
                        controller: _name,
                        focus: _nameFocus,
                        label: '姓名',
                        keyboardType: TextInputType.name,
                        action: TextInputAction.next,
                        error: _nameError,
                        maxLength: 40,
                        onSubmitted: (_) => _phoneFocus.requestFocus(),
                        onChanged: (_) => setState(() {
                          _nameError = null;
                          _resetFeedback();
                        }),
                      ),
                      const SizedBox(height: 12),
                      _field(
                        key: const Key('campus-sign-in-phone'),
                        controller: _phone,
                        focus: _phoneFocus,
                        label: '手机号',
                        keyboardType: TextInputType.phone,
                        action: TextInputAction.next,
                        error: _phoneError,
                        formatters: [
                          FilteringTextInputFormatter.allow(
                            RegExp(r'[0-9+\s-]'),
                          ),
                        ],
                        maxLength: 20,
                        onSubmitted: (_) => _codeFocus.requestFocus(),
                        onChanged: (_) => setState(() {
                          _phoneError = null;
                          _challengePhone = null;
                          _challengeId = null;
                          _smsMutationId = null;
                          _retrySeconds = 0;
                          _retryTimer?.cancel();
                          _resetFeedback();
                        }),
                      ),
                      const SizedBox(height: 12),
                      LayoutBuilder(
                        builder: (context, box) {
                          final input = _field(
                            key: const Key('campus-sign-in-code'),
                            controller: _code,
                            focus: _codeFocus,
                            label: '短信验证码',
                            keyboardType: TextInputType.number,
                            action: TextInputAction.done,
                            error: _codeError,
                            formatters: [
                              FilteringTextInputFormatter.digitsOnly,
                            ],
                            maxLength: 8,
                            onSubmitted: (_) => _signIn(),
                            onChanged: (_) => setState(() {
                              _codeError = null;
                              _resetFeedback();
                            }),
                          );
                          final sms = ShellContact(
                            radius: 18,
                            feedbackInsets: const EdgeInsets.symmetric(
                              vertical: 6,
                            ),
                            scale: 1,
                            child: TextButton(
                              key: const Key('campus-sign-in-sms'),
                              onPressed: _canEdit && _retrySeconds == 0
                                  ? _requestSms
                                  : null,
                              style: TextButton.styleFrom(
                                minimumSize: const Size(104, 48),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                ),
                                shape: const StadiumBorder(),
                                foregroundColor: p.link,
                                textStyle: const TextStyle(
                                  fontFamily: kXFont,
                                  fontFamilyFallback: kXFontFallback,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w500,
                                ),
                                overlayColor: Colors.transparent,
                              ),
                              child: Text(
                                _retrySeconds > 0
                                    ? '$_retrySeconds s'
                                    : '获取验证码',
                              ),
                            ),
                          );
                          if (largeText || box.maxWidth < 310) {
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [input, const SizedBox(height: 8), sms],
                            );
                          }
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Expanded(child: input),
                              const SizedBox(width: 8),
                              sms,
                            ],
                          );
                        },
                      ),
                      // One contextual, accessible delivery status. It does
                      // not fabricate progress or consume the bottom nav/IME.
                      if (reduced)
                        feedback
                      else
                        AnimatedSize(
                          duration: SceneMotion.feedback,
                          curve: SceneMotion.snap,
                          alignment: Alignment.topLeft,
                          child: feedback,
                        ),
                      const SizedBox(height: 16),
                      // A single editorial action, not a full-width Material
                      // slab. Its circular visible ink is independent of the
                      // entire accessible row.
                      ShellContact(
                        radius: 20,
                        feedbackSize: const Size.square(40),
                        feedbackAlignment: Alignment.centerRight,
                        paintInkOverChild: true,
                        scale: 1,
                        child: TextButton(
                          key: const Key('campus-sign-in-submit'),
                          onPressed: _canEdit ? _signIn : null,
                          style: TextButton.styleFrom(
                            minimumSize: const Size.fromHeight(56),
                            foregroundColor: p.primaryText,
                            shape: const StadiumBorder(),
                            padding: EdgeInsets.zero,
                            overlayColor: Colors.transparent,
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              Flexible(
                                child: Text(
                                  '登录',
                                  style: TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w600,
                                    color: p.primaryText,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 18),
                              Container(
                                width: 40,
                                height: 40,
                                decoration: BoxDecoration(
                                  color: p.primaryText,
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  Icons.arrow_forward_rounded,
                                  size: 21,
                                  color: p.background,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (widget.remote == null)
                        ShellContact(
                          radius: 20,
                          feedbackSize: Size(
                            MediaQuery.textScalerOf(context).scale(14) *
                                    widget.localActionLabel.length +
                                18,
                            math.max(
                              36.0,
                              MediaQuery.textScalerOf(context).scale(14) * 1.4 +
                                  8,
                            ),
                          ),
                          feedbackAlignment: Alignment.centerLeft,
                          scale: 1,
                          child: TextButton(
                            key: const Key('campus-sign-in-local'),
                            onPressed: () => _leave(widget.onLocalExperience),
                            style: TextButton.styleFrom(
                              minimumSize: const Size.fromHeight(48),
                              foregroundColor: p.link,
                              textStyle: const TextStyle(
                                fontFamily: kXFont,
                                fontFamilyFallback: kXFontFallback,
                                fontSize: 14,
                                fontWeight: FontWeight.w500,
                              ),
                              padding: EdgeInsets.zero,
                              alignment: Alignment.centerLeft,
                              shape: const StadiumBorder(),
                              overlayColor: Colors.transparent,
                            ),
                            child: Text(widget.localActionLabel),
                          ),
                        ),
                      if (widget.remote != null &&
                          widget.onServiceSettings != null)
                        TextButton(
                          onPressed: _busy ? null : widget.onServiceSettings,
                          child: const Text('服务连接'),
                        ),
                      if (widget.remote == null &&
                          widget.localPreferenceError != null)
                        Semantics(
                          liveRegion: true,
                          child: Column(
                            children: [
                              Text(
                                widget.localPreferenceError!,
                                style: TextStyle(color: p.danger),
                              ),
                              TextButton(
                                onPressed: widget.onRetryLocalPreference,
                                child: const Text('重试保存'),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _field({
    required Key key,
    required TextEditingController controller,
    required FocusNode focus,
    required String label,
    required TextInputType keyboardType,
    required TextInputAction action,
    required int maxLength,
    required ValueChanged<String> onChanged,
    required ValueChanged<String> onSubmitted,
    String? error,
    List<TextInputFormatter>? formatters,
  }) {
    final p = CampusPalette.of(context);
    UnderlineInputBorder border(Color color, {double width = 1}) =>
        UnderlineInputBorder(
          borderSide: BorderSide(color: color, width: width),
        );
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      // Real native editor (no replacement input connection). The preview
      // opts out of IME learning/suggestions and autofill; it never reads
      // incoming SMS or persists any value in the app.
      child: MotionTextField(
        key: key,
        controller: controller,
        focusNode: focus,
        enabled: _canEdit,
        keyboardType: keyboardType,
        textInputAction: action,
        enableIMEPersonalizedLearning: false,
        enableSuggestions: false,
        autocorrect: false,
        autofillHints: null,
        maxLength: maxLength,
        inputFormatters: formatters,
        onChanged: onChanged,
        onSubmitted: onSubmitted,
        style: TextStyle(
          fontFamily: kXFont,
          fontFamilyFallback: kXFontFallback,
          fontSize: 16,
          fontWeight: FontWeight.w400,
          color: p.primaryText,
        ),
        cursorColor: p.schoolAccent,
        decoration: InputDecoration(
          isDense: true,
          labelText: label,
          floatingLabelBehavior: FloatingLabelBehavior.always,
          filled: false,
          errorText: error,
          errorMaxLines: 3,
          counterText: '',
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 0,
            vertical: 5,
          ),
          enabledBorder: border(
            Color.alphaBlend(
              p.secondaryText.withValues(alpha: p.isDark ? .34 : .22),
              p.background,
            ),
          ),
          focusedBorder: border(p.schoolAccent, width: 1.5),
          errorBorder: border(p.danger),
          focusedErrorBorder: border(p.danger, width: 1.5),
          labelStyle: TextStyle(
            fontSize: 14,
            color: p.secondaryText,
            fontWeight: FontWeight.w400,
          ),
          floatingLabelStyle: TextStyle(
            fontSize: 17,
            color: p.secondaryText,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
    );
  }
}
