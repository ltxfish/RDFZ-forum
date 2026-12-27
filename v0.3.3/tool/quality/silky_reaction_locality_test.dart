// Independent real-app QA: optimistic reactions must not invalidate all other
// visible cards. Baseline prints its counts; optimized candidate gates locality.
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/widgets/post_tile.dart';
import 'qa_navigation.dart';

void main() {
  testWidgets(
    'a real like and bookmark update the target, not neighboring feed cards',
    (t) async {
      t.view.devicePixelRatio = 2;
      t.view.physicalSize = const Size(792, 1760);
      addTearDown(t.view.reset);
      final epoch = DateTime.utc(2030, 1, 2);
      final data = jsonEncode({
        'schema': 1,
        'mine': [
          for (int i = 0; i < 30; i++)
            {
              'id': 'locality-$i',
              'author': 'focus',
              'body': 'locality $i 校园样本',
              'board': '本班级',
              'classId': ForumStore.demoClass,
              'at': epoch.millisecondsSinceEpoch - i * 8000,
            },
        ],
      });
      const channel = MethodChannel('campus.local');
      final m =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      m.setMockMethodCallHandler(
        channel,
        (c) async => c.method == 'read' ? data : null,
      );
      addTearDown(() => m.setMockMethodCallHandler(channel, null));
      final store = ForumStore(clock: () => epoch);
      await store.load();
      await t.pumpWidget(ForumApp(store: store));
      await t.pump();
      await t.pump(const Duration(seconds: 2));
      await t.pumpAndSettle();
      await qaChooseChannel(t, '本班级');
      Map<String, PostTile> tiles() => {
        for (final tile in t.widgetList<PostTile>(find.byType(PostTile)))
          if (tile.data.id.startsWith('locality-')) tile.data.id: tile,
      };
      const id = 'locality-0';
      final counts = <String, int>{};
      final prior = debugOnRebuildDirtyWidget;
      debugOnRebuildDirtyWidget = (e, _) {
        final w = e.widget;
        if (w is PostTile) counts[w.data.id] = (counts[w.data.id] ?? 0) + 1;
      };
      addTearDown(() => debugOnRebuildDirtyWidget = prior);
      final all = <String, Object>{};
      for (final operation in ['喜欢', '收藏']) {
        final before = tiles();
        expect(before.length, greaterThan(2));
        expect(before.containsKey(id), isTrue);
        counts.clear();
        final target = find
            .descendant(
              of: find.byWidget(before[id]!),
              matching: find.byWidgetPredicate(
                (w) =>
                    w is Semantics &&
                    w.properties.button == true &&
                    (w.properties.label ?? '').startsWith(operation),
              ),
            )
            .hitTestable();
        expect(target, findsOneWidget);
        await t.tap(target);
        await t.pump();
        await t.pumpAndSettle();
        final after = tiles();
        final model = store.postById(id)!;
        expect(operation == '喜欢' ? model.liked : model.bookmarked, isTrue);
        expect(
          operation == '喜欢'
              ? after[id]!.data.liked
              : after[id]!.data.bookmarked,
          isTrue,
        );
        final otherRecreated = before.keys
            .where(
              (k) =>
                  k != id &&
                  after.containsKey(k) &&
                  !identical(before[k], after[k]),
            )
            .toList();
        final otherBuilt = counts.keys.where((k) => k != id).toList();
        all[operation] = {
          'post_tile_builds': Map<String, int>.of(counts),
          'other_card_widgets_recreated': otherRecreated,
          'other_card_elements_built': otherBuilt,
        };
        if (Platform.environment['RDFZ_REQUIRE_TILE_LOCALITY'] == '1') {
          expect(
            otherRecreated,
            isEmpty,
            reason: 'unchanged cards retain widget identity',
          );
          expect(
            otherBuilt,
            isEmpty,
            reason: 'unchanged cards are not rebuilt during target reaction',
          );
        }
      }
      stdout.writeln('RDFZ_REACTION_LOCALITY ${jsonEncode(all)}');
      expect(t.takeException(), isNull);
    },
  );
}
