import 'package:flutter/material.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/widgets/motion/local_receipt.dart';

/// A public row can disappear immediately when a review hold begins. Its
/// context is then unmounted, but its route's receipt host remains the real
/// feedback/undo owner. Capture only that stable host before
/// mutating visibility; never retain the now unauthorized post body.
Future<void> presentLocalReviewFeedback(
  BuildContext context,
  ForumStore store,
  String postId, {
  bool appeal = false,
}) async {
  final current = store.postById(postId);
  if (current == null) return;
  final host = LocalReceipt.capture(context);

  void feedback(
    String text, {
    LocalReceiptAction? action,
    LocalReceiptTone tone = LocalReceiptTone.neutral,
  }) => host?.show(
    text,
    action: action,
    tone: tone,
    duration: Duration(seconds: action == null ? 2 : 5),
  );

  final receipt = await store.recordLocalReview(current, appealRequest: appeal);
  if (receipt == null) {
    feedback('本机标记未保存或已存在', tone: LocalReceiptTone.error);
    return;
  }
  feedback(
    appeal ? '复核申请已记录在本机' : '已在本机标记待复核',
    tone: LocalReceiptTone.pending,
    action: LocalReceiptAction('撤销', () async {
      final ok = await store.undoLocalReview(receipt);
      feedback(
        ok ? '已撤销本机标记；公开仍需审核' : '无法撤销：状态已变化或保存失败',
        // This receipt never implies that the old public permission returns.
        tone: ok ? LocalReceiptTone.pending : LocalReceiptTone.error,
      );
    }),
  );
}
