import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/compose_detail/compose_screen.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'normal home composer sends school candidate only into class feed',
    (t) async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('campus.local'),
            (m) async => m.method == 'read' ? '{}' : null,
          );
      final s = ForumStore.instance;
      await s.load();
      await t.pumpWidget(ForumApp(store: s));
      await t.pump();
      await t.pump(const Duration(seconds: 2));
      await t.pump();
      await t.tap(find.text('全校').hitTestable().first);
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('nav-compose')).hitTestable().first);
      await t.pumpAndSettle();
      expect(find.byType(ComposeScreen), findsOneWidget);
      expect(find.text('审核未连接 · 仅本机保存'), findsOneWidget);
      const body = '招募天文观察小队';
      await t.enterText(find.byType(TextField).last, body);
      await t.pump();
      await t.tap(find.text('保存申请'));
      await t.pumpAndSettle();
      expect(s.feedFor('全校').any((p) => p.body == body), isFalse);
      expect(s.feedFor('为你推荐').any((p) => p.body == body), isFalse);
      expect(s.feedFor('本班级').any((p) => p.body == body), isTrue);
      expect(find.byType(ComposeScreen), findsNothing);
      await t.tap(find.text('本班').hitTestable().first);
      await t.pumpAndSettle();
      expect(find.text(body), findsWidgets);
      await t.tap(find.byKey(const Key('nav-compose')).hitTestable().first);
      await t.pumpAndSettle();
      expect(find.text('仅本机保存'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      await t.pump();
    },
  );
}
