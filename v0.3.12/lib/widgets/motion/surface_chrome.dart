import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// While two real appearances share the screen, the system's icons must
/// contrast with the pixels underneath them, not merely the requested theme.
/// These transparent paint annotations sit above the affected surface only
/// during its transition. They never intercept pointer or accessibility input.
class MotionSystemBars extends StatelessWidget {
  const MotionSystemBars({
    super.key,
    required this.animation,
    required this.darkAt,
    required this.child,
  });

  final Animation<double> animation;
  final bool Function(Size size, Offset point, double progress) darkAt;
  final Widget child;

  static SystemUiOverlayStyle style(bool dark) => SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
    statusBarBrightness: dark ? Brightness.dark : Brightness.light,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarDividerColor: Colors.transparent,
    systemNavigationBarIconBrightness: dark
        ? Brightness.light
        : Brightness.dark,
    systemNavigationBarContrastEnforced: false,
    systemStatusBarContrastEnforced: false,
  );

  @override
  Widget build(BuildContext context) {
    final insets = MediaQuery.viewPaddingOf(context);
    return LayoutBuilder(
      builder: (context, box) => Stack(
        fit: StackFit.expand,
        children: [
          child,
          if (insets.top > 0 || insets.bottom > 0)
            IgnorePointer(
              child: ExcludeSemantics(
                child: AnimatedBuilder(
                  animation: animation,
                  builder: (context, _) {
                    final size = box.biggest;
                    final at = animation.value;
                    return Stack(
                      fit: StackFit.expand,
                      children: [
                        if (insets.top > 0)
                          Positioned(
                            top: 0,
                            left: 0,
                            right: 0,
                            height: insets.top,
                            child: AnnotatedRegion<SystemUiOverlayStyle>(
                              value: style(
                                darkAt(
                                  size,
                                  Offset(size.width / 2, insets.top / 2),
                                  at,
                                ),
                              ),
                              child: const SizedBox.expand(),
                            ),
                          ),
                        if (insets.bottom > 0)
                          Positioned(
                            bottom: 0,
                            left: 0,
                            right: 0,
                            height: insets.bottom,
                            child: AnnotatedRegion<SystemUiOverlayStyle>(
                              value: style(
                                darkAt(
                                  size,
                                  Offset(
                                    size.width / 2,
                                    size.height - insets.bottom / 2,
                                  ),
                                  at,
                                ),
                              ),
                              child: const SizedBox.expand(),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ),
        ],
      ),
    );
  }
}
