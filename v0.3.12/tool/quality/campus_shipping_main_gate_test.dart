// Exercise the actual shipping main() with no server define and only simulated
// native preference channels. No old ForumStore read or seeded login is allowed.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/forum_scope.dart';
import 'package:tweaxy/backend/campus_online_app.dart';
import 'package:tweaxy/main.dart' as shipping;
import 'package:tweaxy/onboarding/campus_sign_in.dart';
import 'package:tweaxy/onboarding/campus_welcome.dart';
import 'advanced_test_support.dart';

void main() {
  for (final priorWelcome in [false, true]) {
    final stateLabel = priorWelcome ? 'existing legacy preference' : 'fresh';
    testWidgets(
      'actual shipping main $stateLabel cannot load local forum or authenticate unconfigured',
      (t) async {
        advancedViewport(t);
        await advancedCjk(t);
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        final methods = <String>[];
        const appearance = MethodChannel('campus.local');
        const usage = MethodChannel('campus.usage.health');
        messenger.setMockMethodCallHandler(appearance, (call) async {
          methods.add(call.method);
          if (call.method == 'readAppearance')
            return <String, Object?>{
              'dark': false,
              'welcomeDone': priorWelcome,
              // Deliberately demonstrate that an old local experience preference
              // cannot enable developer mode in the shipping main.
              'localExperienceActive': true,
            };
          if (call.method == 'writeAppearance') return null;
          throw PlatformException(code: 'unexpected_local_forum_access');
        });
        messenger.setMockMethodCallHandler(usage, (call) async {
          if (call.method == 'read') return null; // budget disabled
          throw PlatformException(code: 'unexpected_usage_write');
        });
        addTearDown(() {
          messenger.setMockMethodCallHandler(appearance, null);
          messenger.setMockMethodCallHandler(usage, null);
        });
        final startup = shipping.main();
        await t.pump();
        await startup;
        // Real shipping root, original native splash adapter and gate.
        await t.pump();
        for (var i = 0; i < 40; ++i) {
          await t.pump(const Duration(milliseconds: 50));
        }
        final app = t.widget<CampusOnlineApp>(find.byType(CampusOnlineApp));
        expect(app.nativeLaunch, isTrue);
        expect(app.session.backend.configured, isFalse);
        expect(app.session.session, isNull);
        expect(find.byType(shipping.ForumApp), findsNothing);
        expect(find.byType(ForumScope, skipOffstage: false), findsNothing);
        if (!priorWelcome) {
          expect(find.byType(CampusWelcome), findsOneWidget);
          final skip = find.byKey(const Key('welcome-skip')).hitTestable();
          expect(skip, findsOneWidget);
          await t.tap(skip);
        }
        await t.pump();
        await t.pump(const Duration(milliseconds: 300));
        expect(find.byType(CampusSignInPage), findsOneWidget);
        expect(
          find.byKey(const Key('campus-sign-in-local'), skipOffstage: false),
          findsNothing,
        );
        expect(find.text('服务暂不可用'), findsOneWidget);
        for (final fieldKey in ['name', 'phone', 'code']) {
          final field = find.descendant(
            of: find.byKey(Key('campus-sign-in-$fieldKey')),
            matching: find.byType(TextField),
          );
          expect(t.widget<TextField>(field).enabled, isFalse);
        }
        for (final action in ['sms', 'submit']) {
          expect(
            t
                .widget<TextButton>(find.byKey(Key('campus-sign-in-$action')))
                .onPressed,
            isNull,
          );
        }
        expect(methods.first, 'readAppearance');
        expect(
          methods.every(
            (method) =>
                method == 'readAppearance' || method == 'writeAppearance',
          ),
          isTrue,
          reason: 'Shipping main must never load or persist seeded ForumStore.',
        );
        expect(app.session.session, isNull);
        await t.pumpWidget(const SizedBox.shrink());
        app.session.dispose();
        app.appearance.dispose();
        await t.pump();
      },
    );
  }
}
