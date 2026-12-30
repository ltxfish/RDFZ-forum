import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/widgets/motion/page_return.dart';
import 'package:tweaxy/widgets/motion/scene_motion.dart';
import '../tool/quality/advanced_test_support.dart';

void main() {
  testWidgets('thread keeps source visible at zero, resolves text and reply '
      'field early, and retraces on interruption', (t) async {
    advancedViewport(t);
    final root = GlobalKey();
    const pageKey = Key('thread surface');
    const replyKey = Key('reply area');
    final duration = SceneMotion.readingEnter.inMilliseconds;
    // A solid destination isolates the actual layer alpha from text
    // antialiasing, platform fonts and any media in the Navigator overlay.
    Future<({Color pixel, Rect page, Rect reply})> frame(int ms) async {
      await t.pumpWidget(
        RepaintBoundary(
          key: root,
          child: Stack(
            alignment: Alignment.topLeft,
            fit: StackFit.expand,
            children: [
              const ColoredBox(color: Color(0xff0000ff)),
              ForumPageTurn(
                page: ms / duration,
                cover: 0,
                background: Colors.white,
                rtl: false,
                reading: true,
                threadEntrance: true,
                child: const RepaintBoundary(
                  key: pageKey,
                  child: ColoredBox(
                    color: Color(0xffff0000),
                    child: Stack(
                      alignment: Alignment.topLeft,
                      children: [
                        Positioned(
                          bottom: 24,
                          left: 12,
                          right: 12,
                          height: 48,
                          child: SizedBox(key: replyKey),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
      return (
        pixel: (await advancedShot(t, root)).at(const Offset(198, 440)),
        page: t.getRect(find.byKey(pageKey)),
        reply: t.getRect(find.byKey(replyKey)),
      );
    }

    expect((await frame(0)).pixel.b, 1);
    final early = await frame(25);
    final middle = await frame(50);
    final late = await frame(100);
    expect(early.pixel.r, inExclusiveRange(.05, .25));
    expect(middle.pixel.r, inExclusiveRange(.40, .60));
    expect(late.pixel.r, greaterThan(.98));
    expect(late.reply.bottom, lessThan(880));
    expect(late.page.width, inExclusiveRange(396, 396 * 1.03));
    expect(late.page.center, const Offset(198, 440));
    expect(await frame(50), middle);
    expect(await frame(25), early);
    expect((await frame(0)).pixel.b, 1);
    final settled = await frame(duration);
    expect(settled.page, const Rect.fromLTWH(0, 0, 396, 880));
    expect(settled.pixel.r, 1);
    // A completed push keeps the established horizontal Back.
    final back = await frame(150);
    expect(back.page.width, closeTo(396, .01));
    expect(back.page.left, greaterThan(0));
  });
}
