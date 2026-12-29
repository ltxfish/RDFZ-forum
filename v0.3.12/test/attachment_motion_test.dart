import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/widgets/motion/motion_attachment.dart';

class Harness extends StatefulWidget {
  const Harness({super.key, this.reduced = false});
  final bool reduced;
  @override
  State<Harness> createState() => HarnessState();
}

class HarnessState extends State<Harness> {
  String? identity = 'photo-A';
  int removals = 0, taps = 0, disposed = 0;
  void replace() => setState(() => identity = 'photo-B');
  void remove() => setState(() => identity = null);
  void insert() => setState(() => identity = 'photo-C');
  @override
  Widget build(BuildContext c) => MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(
        size: const Size(390, 844),
        disableAnimations: widget.reduced,
      ),
      child: Scaffold(
        body: Center(
          child: SizedBox(
            width: 300,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                MotionAttachment(
                  key: const ValueKey('slot'),
                  identity: identity,
                  child: identity == null
                      ? null
                      : _Media(
                          key: ValueKey<String>(identity!),
                          label: identity!,
                          onTap: () => taps++,
                          onDispose: () => disposed++,
                        ),
                  onRemove: () => setState(() {
                    identity = null;
                    removals++;
                  }),
                ),
                const SizedBox(height: 30, key: ValueKey('after')),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _Media extends StatefulWidget {
  const _Media({
    super.key,
    required this.label,
    required this.onTap,
    required this.onDispose,
  });
  final String label;
  final VoidCallback onTap, onDispose;
  @override
  State<_Media> createState() => _MediaState();
}

class _MediaState extends State<_Media> {
  @override
  void dispose() {
    widget.onDispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: widget.onTap,
    child: Container(
      height: 180,
      color: Colors.blueGrey,
      alignment: Alignment.center,
      child: Text(widget.label),
    ),
  );
}

void main() {
  testWidgets(
    'single real attachment follows drag, cancels without deletion, commits deliberate swipe',
    (t) async {
      final k = GlobalKey<HarnessState>();
      await t.pumpWidget(Harness(key: k));
      await t.pumpAndSettle();
      final photo = find.byKey(const ValueKey('photo-A'));
      final initial = t.getCenter(photo);
      await t.tap(photo);
      await t.pump();
      expect(k.currentState!.taps, 1);
      final cancel = await t.startGesture(initial);
      await cancel.moveBy(const Offset(-55, 0));
      await t.pump(const Duration(milliseconds: 75));
      expect(t.getCenter(photo).dx, lessThan(initial.dx));
      await cancel.cancel();
      await t.pumpAndSettle();
      expect(t.getCenter(photo), initial);
      expect(k.currentState!.removals, 0);
      expect(k.currentState!.disposed, 0);
      final short = await t.startGesture(initial);
      for (var i = 0; i < 5; i++) {
        await short.moveBy(const Offset(-13, 0));
        await t.pump(const Duration(milliseconds: 100));
      }
      await t.pump(const Duration(milliseconds: 100));
      await short.up();
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('photo-A')), findsOneWidget);
      expect(k.currentState!.removals, 0);
      // Even a pointer cancellation *after* crossing 60% must retain the
      // actual attachment, not run the normal release callback.
      final deep = await t.startGesture(initial);
      for (var i = 0; i < 9; i++) {
        await deep.moveBy(const Offset(-26, 0));
        await t.pump(const Duration(milliseconds: 55));
      }
      expect(t.getCenter(photo).dx, lessThan(initial.dx - 185));
      await deep.cancel();
      await t.pumpAndSettle();
      expect(k.currentState!.identity, 'photo-A');
      expect(k.currentState!.removals, 0);
      expect(t.getCenter(photo), initial);

      final firstFinger = await t.startGesture(initial);
      for (var i = 0; i < 9; i++) {
        await firstFinger.moveBy(const Offset(-26, 0));
        await t.pump(const Duration(milliseconds: 45));
      }
      // A second finger (pinch intent or accidental touch) aborts removal.
      final secondFinger = await t.startGesture(initial + const Offset(8, 0));
      await t.pump();
      await firstFinger.up();
      await secondFinger.up();
      await t.pumpAndSettle();
      expect(k.currentState!.removals, 0);
      expect(t.getCenter(photo), initial);

      // High velocity below the physical threshold cannot delete.
      await t.fling(photo, const Offset(-72, 0), 2600);
      await t.pumpAndSettle();
      expect(k.currentState!.removals, 0);
      expect(t.getCenter(photo), initial);

      // Normal release starts a settle which can be caught and reversed.
      final release = await t.startGesture(initial);
      for (var i = 0; i < 8; i++) {
        await release.moveBy(const Offset(-26, 0));
        await t.pump(const Duration(milliseconds: 55));
      }
      await release.up();
      await t.pump(const Duration(milliseconds: 16));
      final recover = await t.startGesture(initial);
      for (var i = 0; i < 9; i++) {
        await recover.moveBy(const Offset(28, 0));
        await t.pump(const Duration(milliseconds: 10));
      }
      await recover.up();
      await t.pumpAndSettle();
      expect(k.currentState!.removals, 0);
      expect(t.getCenter(photo), initial);
      final commit = await t.startGesture(initial);
      for (var i = 0; i < 9; i++) {
        await commit.moveBy(const Offset(-27, 0));
        await t.pump(const Duration(milliseconds: 65));
      }
      await commit.up();
      await t.pumpAndSettle();
      expect(k.currentState!.removals, 1);
      expect(k.currentState!.identity, isNull);
      expect(find.byType(_Media), findsNothing);
      expect(k.currentState!.disposed, 1);
      expect(t.getSize(find.byKey(const ValueKey('slot'))).height, 0);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'replacement unmounts discarded media immediately; reduced motion does not animate layout',
    (t) async {
      final k = GlobalKey<HarnessState>();
      await t.pumpWidget(Harness(key: k, reduced: true));
      await t.pump();
      expect(t.getSize(find.byKey(const ValueKey('slot'))).height, 192);
      k.currentState!.replace();
      await t.pump();
      expect(find.byKey(const ValueKey('photo-A')), findsNothing);
      expect(find.byKey(const ValueKey('photo-B')), findsOneWidget);
      expect(k.currentState!.disposed, 1);
      k.currentState!.remove();
      await t.pump();
      expect(t.getSize(find.byKey(const ValueKey('slot'))).height, 0);
      k.currentState!.insert();
      await t.pump();
      expect(t.getSize(find.byKey(const ValueKey('slot'))).height, 192);
      expect(find.byKey(const ValueKey('photo-C')), findsOneWidget);

      expect(t.takeException(), isNull);
    },
  );
}
