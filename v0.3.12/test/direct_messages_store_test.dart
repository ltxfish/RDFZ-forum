import 'package:flutter/material.dart';
import 'package:tweaxy/direct_messages/direct_message_pages.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/direct_messages/direct_message_store.dart';

class _Memory implements DirectMessageStorage {
  final data = <String, String>{};
  bool failNext = false;
  Completer<void>? blockWrite;
  Completer<void>? writeStarted;
  @override
  Future<String?> read(String account) async => data[account];
  @override
  Future<void> write(String account, String json) async {
    if (failNext) {
      failNext = false;
      throw StateError('fixture disk error');
    }
    final gate = blockWrite;
    if (gate != null) {
      blockWrite = null;
      writeStarted?.complete();
      await gate.future;
    }
    data[account] = json;
  }
}

DirectMessageStore makeStore(
  DirectMessageStorage memory,
  ValueNotifier<bool> allowed, {
  String account = 'demo-account-a',
}) => DirectMessageStore(
  account: account,
  peers: const [DirectPeer('orbit', '示例同学'), DirectPeer('read', '另一示例同学')],
  storage: memory,
  allowsContact: () => allowed.value,
  restrictionChanges: allowed,
  clock: () => DateTime.utc(2026, 12, 26, 9, 0),
);

/// Actual filesystem reload in the host sandbox. The Android production
/// registrar is separately implemented with AtomicFile, not emulated as a
/// confirmed Android write by this host test.
class _HostFiles implements DirectMessageStorage {
  _HostFiles(this.directory);
  final Directory directory;
  File file(String account) =>
      File('${directory.path}/${base64Url.encode(utf8.encode(account))}.json');
  @override
  Future<String?> read(String account) async {
    final f = file(account);
    return await f.exists() ? f.readAsString() : null;
  }

  @override
  Future<void> write(String account, String json) async {
    final f = file(account);
    final next = File('${f.path}.next');
    await next.writeAsString(json, flush: true);
    await next.rename(f.path);
  }
}

void main() {
  testWidgets(
    'new contact with text offers request, then preserves the draft for a separate save',
    (t) async {
      final allowed = ValueNotifier(true);
      addTearDown(allowed.dispose);
      final store = makeStore(_Memory(), allowed);
      addTearDown(store.dispose);
      await store.ensureLoaded();
      await t.pumpWidget(
        MaterialApp(
          home: DirectThreadPage(store: store, peerId: 'orbit'),
        ),
      );
      await t.pumpAndSettle();
      final action = find.byKey(const Key('direct-message-save-local'));
      await t.enterText(find.byKey(const Key('direct-message-draft')), '有内容');
      await t.pump();
      expect(find.byTooltip('先记录联系请求，保留草稿'), findsOneWidget);
      await t.tap(action);
      await t.pumpAndSettle();
      expect(find.text('请输入内容或添加附件'), findsNothing);
      expect(store.thread('orbit')!.messages, isEmpty);
      expect(find.text('有内容'), findsOneWidget);
      await t.tap(action);
      await t.pumpAndSettle();
      expect(store.thread('orbit')!.messages.single.text, '有内容');
      await t.pumpWidget(const SizedBox());
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'pending message enters after local storage succeeds and stays unsent',
    (t) async {
      final disk = _Memory();
      final allowed = ValueNotifier(true);
      addTearDown(allowed.dispose);
      final local = makeStore(disk, allowed);
      addTearDown(local.dispose);
      await local.ensureLoaded();
      await local.requestContact('orbit');
      await t.pumpWidget(
        MaterialApp(
          home: DirectThreadPage(store: local, peerId: 'orbit'),
        ),
      );
      await t.pumpAndSettle();
      final field = find.byKey(const Key('direct-message-draft'));
      await t.enterText(field, '周末有空吗');
      await t.pump();
      await t.tap(find.byKey(const Key('direct-message-save-local')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 90));
      expect(local.thread('orbit')!.messages.single.text, '周末有空吗');
      expect(find.textContaining('待连接 · 未发送'), findsOneWidget);
      expect(find.text('发送成功'), findsNothing);
      await t.pumpAndSettle();
      await t.pumpWidget(const SizedBox());
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    },
  );

  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'durable per-account local queue, failed save preserves draft, block cancels and report stays local',
    () async {
      final memory = _Memory();
      final allowed = ValueNotifier(true);
      var s = makeStore(memory, allowed);
      await s.ensureLoaded();
      expect((await s.queueLocal('orbit', '不应直接记录')).ok, false);
      expect((await s.requestContact('orbit')).ok, true);
      expect((await s.saveDraft('orbit', '明天一起复习')).ok, true);
      memory.failNext = true;
      expect((await s.queueLocal('orbit', '明天一起复习')).ok, false);
      expect(s.thread('orbit')!.draft, '明天一起复习');
      expect(s.thread('orbit')!.messages, isEmpty);
      expect((await s.queueLocal('orbit', '明天一起复习')).ok, true);
      final id = s.thread('orbit')!.messages.single.id;
      expect(
        s.thread('orbit')!.messages.single.state,
        DirectMessageState.localPending,
      );
      expect(s.thread('orbit')!.draft, isEmpty);
      s.dispose();

      s = makeStore(memory, allowed);
      await s.ensureLoaded();
      expect(s.thread('orbit')!.messages.single.id, id);
      expect((await s.queueLocal('orbit', '第二条本机记录')).ok, true);
      expect(
        s.thread('orbit')!.messages.map((m) => m.id).toSet(),
        hasLength(2),
      );
      expect((await s.stopContact('orbit', block: true)).ok, true);
      expect(s.thread('orbit')!.contact, DirectContact.blockedLocally);
      expect(
        s
            .thread('orbit')!
            .messages
            .every((m) => m.state == DirectMessageState.cancelledLocally),
        true,
      );
      expect((await s.queueLocal('orbit', '屏蔽后不得排队')).ok, false);
      expect(
        (await s.recordReport('orbit', DirectReportReason.harassment)).ok,
        true,
      );
      final raw = jsonDecode(memory.data['demo-account-a']!) as Map;
      final record = (raw['threads'] as List).single as Map;
      expect(record['reports'], [
        {
          'reason': 'harassment',
          'at': DateTime.utc(2026, 12, 26, 9).millisecondsSinceEpoch,
        },
      ]);
      expect((await s.allowAgain('orbit')).ok, true);
      expect(s.thread('orbit')!.contact, DirectContact.none);
      expect((await s.queueLocal('orbit', '解除不应自动恢复')).ok, false);
      expect((await s.clearLocalHistory('orbit')).ok, true);
      expect(s.thread('orbit')!.messages, isEmpty);
      expect(s.thread('orbit')!.reports, hasLength(1));
      final other = makeStore(memory, allowed, account: 'demo-account-b');
      await other.ensureLoaded();
      expect(other.records, isEmpty);
      expect((await other.requestContact('read')).ok, true);
      expect((await s.clearAllLocal()).ok, true);
      expect(s.records, isEmpty);
      expect(other.records, hasLength(1));
      expect(memory.data['demo-account-b'], contains('read'));
      other.dispose();
      s.dispose();
      allowed.dispose();
    },
  );

  test(
    'restriction arriving during atomic queue rolls back, preserves committed draft and allows safety action',
    () async {
      final memory = _Memory();
      final allowed = ValueNotifier(true);
      final s = makeStore(memory, allowed);
      await s.ensureLoaded();
      await s.requestContact('orbit');
      await s.saveDraft('orbit', '原草稿');
      final gate = Completer<void>(), started = Completer<void>();
      memory.blockWrite = gate;
      memory.writeStarted = started;
      final pending = s.queueLocal('orbit', '原草稿');
      await started.future;
      allowed.value = false;
      gate.complete();
      expect((await pending).ok, false);
      expect(s.thread('orbit')!.messages, isEmpty);
      expect(s.thread('orbit')!.draft, '原草稿');
      expect(memory.data['demo-account-a'], contains('原草稿'));
      expect((await s.queueLocal('orbit', '受限')).ok, false);
      expect((await s.saveDraft('orbit', '限制到来前的草稿')).ok, true);
      expect((await s.stopContact('orbit', block: true)).ok, true);
      expect(
        (await s.recordReport('orbit', DirectReportReason.privacy)).ok,
        true,
      );
      expect(s.thread('orbit')!.messages, isEmpty);
      s.dispose();
      allowed.dispose();
    },
  );

  test(
    'invalid account/peer/cached data/contact information fail closed; explicit clear can recover',
    () async {
      final memory = _Memory();
      final allowed = ValueNotifier(true);
      expect(
        () => makeStore(memory, allowed, account: '13000000000'),
        throwsArgumentError,
      );
      final s = makeStore(memory, allowed);
      memory.data['demo-account-a'] =
          '{"schema":1,"account":"another-account","threads":[]}';
      await s.ensureLoaded();
      expect(s.loadError, isNotNull);
      expect(s.records, isEmpty);
      expect((await s.requestContact('orbit')).ok, false);
      expect(memory.data['demo-account-a'], contains('another-account'));
      expect((await s.clearAllLocal()).ok, true);
      expect(s.loadError, isNull);
      expect((await s.requestContact('anonymous-unknown')).ok, false);
      expect((await s.saveDraft('orbit', '我的手机号13000000000')).ok, false);
      expect(memory.data['demo-account-a'], isNot(contains('13000000000')));
      s.dispose();
      allowed.dispose();
    },
  );

  test(
    'real host filesystem persists local unsent records across separate storage instances and owners',
    () async {
      final dir = await Directory.systemTemp.createTemp(
        'rdfz-dm-local-fixture-',
      );
      final allowed = ValueNotifier(true);
      try {
        var store = makeStore(_HostFiles(dir), allowed);
        await store.ensureLoaded();
        expect((await store.requestContact('orbit')).ok, true);
        expect((await store.queueLocal('orbit', '原创本机未发记录')).ok, true);
        await store.flush();
        store.dispose();
        store = makeStore(_HostFiles(dir), allowed);
        await store.ensureLoaded();
        expect(store.thread('orbit')!.messages.single.text, '原创本机未发记录');
        expect(
          store.thread('orbit')!.messages.single.state,
          DirectMessageState.localPending,
        );
        final other = makeStore(
          _HostFiles(dir),
          allowed,
          account: 'demo-account-b',
        );
        await other.ensureLoaded();
        expect(other.records, isEmpty);
        expect((await other.requestContact('read')).ok, true);
        expect((await store.clearAllLocal()).ok, true);
        expect(other.records, hasLength(1));
        store.invalidateSession();
        expect(store.thread('orbit'), isNull);
        expect((await store.requestContact('read')).ok, false);
        store.dispose();
        other.dispose();
        expect(dir.listSync().whereType<File>(), hasLength(2));
      } finally {
        allowed.dispose();
        await dir.delete(recursive: true);
      }
    },
  );

  test(
    'native storage interface sends only local account-scoped method calls',
    () async {
      const channel = MethodChannel('campus.direct_messages.test');
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            return call.method == 'read' ? null : null;
          });
      final storage = NativeDirectMessageStorage(channel: channel);
      expect(await storage.read('demo-account-a'), isNull);
      await storage.write(
        'demo-account-a',
        '{"schema":1,"account":"demo-account-a","threads":[]}',
      );
      expect(calls.map((c) => c.method), ['read', 'write']);
      expect(calls.first.arguments, {'account': 'demo-account-a'});
      expect((calls.last.arguments as Map)['account'], 'demo-account-a');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    },
  );
}
