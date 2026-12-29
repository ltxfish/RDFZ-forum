import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:tweaxy/app/forum_scope.dart';
import 'package:tweaxy/brand/rdfz_mark.dart';
import 'package:tweaxy/splash/splash_reveal.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/motion/elastic_press.dart';
import 'package:tweaxy/widgets/motion/motion_text_field.dart';
import 'package:tweaxy/widgets/motion/theme_reveal.dart';

/// Offline edition. A nickname edits the current local profile only. No
/// credentials, token, network connection, or school identity are requested.
class OfflineLogin extends StatefulWidget {
  const OfflineLogin({super.key, this.onBrandDeparture});
  final ValueChanged<BrandEntryOrigin?>? onBrandDeparture;
  @override
  State<OfflineLogin> createState() => _OfflineLoginState();
}

class _OfflineLoginState extends State<OfflineLogin>
    with SingleTickerProviderStateMixin {
  late final _entry = AnimationController(vsync: this);
  bool _started = false;
  bool _quick = false;
  Animation<double> _stage(double start, double end) => _entry.drive(
    CurveTween(curve: Interval(start, end, curve: Curves.easeOutCubic)),
  );

  Widget _appear(double start, Widget child) {
    final step = _stage(start, 1);
    return SlideTransition(
      position: step.drive(
        Tween(begin: Offset(0, _quick ? .025 : .07), end: Offset.zero),
      ),
      child: FadeTransition(opacity: step, child: child),
    );
  }

  final _brandKey = GlobalKey(debugLabel: 'offline-login-brand');
  final _name = TextEditingController();
  final _focus = FocusNode();
  bool _loaded = false, _busy = false;
  String? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final motion = AppearanceScope.of(context).motion;
    if (MediaQuery.disableAnimationsOf(context) || motion == MotionStyle.off) {
      _entry.value = 1;
      _started = true;
    } else if (!_started) {
      _started = true;
      _quick = motion == MotionStyle.quick;
      final native =
          context.findAncestorWidgetOfExactType<SplashReveal>() != null;
      _entry.duration = Duration(
        milliseconds: _quick ? (native ? 480 : 245) : (native ? 820 : 560),
      );
      _entry.forward();
    }
    final store = ForumScope.of(context);
    if (!_loaded && store.loaded && store.loadError == null) {
      _loaded = true;
      _name.text = store.me.name;
    }
  }

  @override
  void dispose() {
    _entry.dispose();
    _name.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    final store = ForumScope.read(context);
    if (_busy || !store.loaded || store.loadError != null) return;
    final name = _name.text.trim();
    if (name.isEmpty || name.runes.length > 24) {
      setState(() => _error = name.isEmpty ? '请输入昵称' : '昵称最多 24 个字');
      _focus.requestFocus();
      return;
    }
    final a = AppearanceScope.of(context);
    _focus.unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    final ok =
        name == store.me.name ||
        await store.updateLocalProfile(name, store.me.bio);
    if (!mounted) return;
    if (!ok) {
      setState(() {
        _busy = false;
        _error = '保存失败，请重试';
      });
      return;
    }
    HapticFeedback.selectionClick();
    // Only a successful local persistence operation can hand off the real
    // current logo geometry. The outgoing form or nickname is never retained.
    final color = CampusPalette.of(context).primaryText;
    widget.onBrandDeparture?.call(
      BrandEntryOrigin.capture(_brandKey, context, color),
    );
    a.enterLocalExperience();
  }

  @override
  Widget build(BuildContext context) {
    final store = ForumScope.of(context);
    final p = CampusPalette.of(context);
    final a = AppearanceScope.of(context);
    final ready = store.loaded && store.loadError == null;
    final inset = MediaQuery.paddingOf(context);
    final reduced = MediaQuery.disableAnimationsOf(context);
    final height = MediaQuery.sizeOf(context).height;
    final hero = (height * .435).clamp(230.0, 440.0);
    return Scaffold(
      backgroundColor: p.background,
      body: LayoutBuilder(
        builder: (context, constraints) {
          return SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Column(
                children: [
                  SizedBox(
                    height: hero,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        ClipRect(
                          child: ScaleTransition(
                            key: const Key('login-campus-motion'),
                            scale: _stage(0, 1).drive(
                              Tween(begin: _quick ? 1.024 : 1.085, end: 1.0),
                            ),
                            child: ExcludeSemantics(
                              child: Image.asset(
                                'assets/campus.jpg',
                                fit: BoxFit.cover,
                                alignment: const Alignment(-.09, 0),
                                cacheWidth: 1440,
                              ),
                            ),
                          ),
                        ),
                        DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              stops: const [0, .37, .58, 1],
                              colors: [
                                p.background.withValues(
                                  alpha: p.isDark ? .46 : .34,
                                ),
                                p.background.withValues(
                                  alpha: p.isDark ? .08 : 0,
                                ),
                                p.background.withValues(alpha: .17),
                                p.background,
                              ],
                            ),
                          ),
                        ),
                        Positioned(
                          top: inset.top + 12,
                          left: 24,
                          right: 18,
                          child: Row(
                            children: [
                              SplashBrandAnchor(
                                child: CustomPaint(
                                  key: _brandKey,
                                  size: const Size(40, 40),
                                  painter: RdfzMarkPainter(
                                    color: p.primaryText,
                                    markWidth: 40,
                                  ),
                                ),
                              ),
                              const Spacer(),
                              Builder(
                                builder: (b) => Material(
                                  color: p.background.withValues(alpha: .84),
                                  shape: const CircleBorder(),
                                  child: IconButton(
                                    tooltip: p.isDark ? '切换浅色' : '切换深色',
                                    onPressed: () {
                                      final box =
                                          b.findRenderObject()! as RenderBox;
                                      ThemeRevealHost.toggle(
                                        b,
                                        currentDark: a.isDark,
                                        apply: a.setDark,
                                        globalOrigin: box.localToGlobal(
                                          box.size.center(Offset.zero),
                                        ),
                                      );
                                    },
                                    icon: Icon(
                                      p.isDark
                                          ? Icons.light_mode_outlined
                                          : Icons.dark_mode_outlined,
                                      color: p.primaryText,
                                      size: 22,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 520),
                    child: _appear(
                      .22,
                      Padding(
                        padding: EdgeInsets.fromLTRB(
                          28,
                          0,
                          28,
                          inset.bottom + 26,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              '人大附中论坛',
                              style: TextStyle(
                                color: p.primaryText,
                                fontSize: 32,
                                height: 1.3,
                                fontWeight: FontWeight.w800,
                                letterSpacing: .4,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              '离线体验  ·  数据仅保存在此设备',
                              style: TextStyle(
                                color: p.secondaryText,
                                fontSize: 14,
                              ),
                            ),
                            SizedBox(height: (height * .05).clamp(26, 50)),
                            if (store.loadError != null) ...[
                              Text(
                                store.loadError!,
                                style: TextStyle(color: p.danger),
                              ),
                              TextButton(
                                onPressed: store.load,
                                child: const Text('重试'),
                              ),
                            ] else if (!ready)
                              Center(
                                child: CircularProgressIndicator(
                                  color: p.selectionAccent,
                                ),
                              )
                            else ...[
                              Text(
                                '昵称',
                                style: TextStyle(
                                  color: p.primaryText,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 15,
                                ),
                              ),
                              const SizedBox(height: 10),
                              MotionTextField(
                                key: const Key('local-nickname'),
                                controller: _name,
                                focusNode: _focus,
                                enabled: !_busy,
                                textInputAction: TextInputAction.done,
                                cursorColor: p.selectionAccent,
                                onChanged: (_) {
                                  if (_error != null)
                                    setState(() => _error = null);
                                },
                                onSubmitted: (_) => _login(),
                                onTapOutside: (_) => _focus.unfocus(),
                                scrollPadding: const EdgeInsets.only(
                                  bottom: 140,
                                ),
                                style: TextStyle(
                                  color: p.primaryText,
                                  fontSize: 17,
                                  height: 1.35,
                                ),
                                decoration: InputDecoration(
                                  filled: true,
                                  fillColor: p.field,
                                  hintText: '输入昵称',
                                  errorText: _error,
                                  border: OutlineInputBorder(
                                    borderSide: BorderSide.none,
                                    borderRadius: BorderRadius.circular(18),
                                  ),
                                  focusedBorder: OutlineInputBorder(
                                    borderSide: BorderSide(
                                      color: p.selectionAccent,
                                      width: 1.5,
                                    ),
                                    borderRadius: BorderRadius.circular(18),
                                  ),
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 18,
                                    vertical: 17,
                                  ),
                                  suffixIcon: ValueListenableBuilder(
                                    valueListenable: _name,
                                    builder: (_, value, child) =>
                                        value.text.isEmpty
                                        ? const SizedBox.shrink()
                                        : IconButton(
                                            tooltip: '清空昵称',
                                            icon: Icon(
                                              Icons.cancel_rounded,
                                              size: 19,
                                              color: p.secondaryText,
                                            ),
                                            onPressed: _busy
                                                ? null
                                                : () {
                                                    _name.clear();
                                                    _focus.requestFocus();
                                                  },
                                          ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 22),
                              _appear(
                                .43,
                                ElasticPress(
                                  tint: p.onAccent.withValues(alpha: .14),
                                  radius: 40,
                                  scale: .964,
                                  paintInkOverChild: true,
                                  child: FilledButton(
                                    key: const Key('local-login'),
                                    style: FilledButton.styleFrom(
                                      backgroundColor: p.accentFill,
                                      disabledBackgroundColor: p.accentFill,
                                      disabledForegroundColor: p.onAccent,
                                      foregroundColor: p.onAccent,
                                      minimumSize: const Size(0, 56),
                                      textStyle: const TextStyle(
                                        fontFamily: kXFont,
                                        fontFamilyFallback: kXFontFallback,
                                        fontSize: 17,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    onPressed: _busy ? null : _login,
                                    child: AnimatedSwitcher(
                                      duration: Duration(
                                        milliseconds: reduced ? 0 : 160,
                                      ),
                                      child: _busy
                                          ? SizedBox.square(
                                              dimension: 22,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2.5,
                                                color: p.onAccent,
                                              ),
                                            )
                                          : const Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Flexible(child: Text('登录')),
                                                SizedBox(width: 9),
                                                Icon(
                                                  Icons.arrow_forward_rounded,
                                                  size: 21,
                                                ),
                                              ],
                                            ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
