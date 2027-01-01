// Pieces shared by the sale screen and «الصادرة».
import '../web/drop_list.dart';
import 'package:flutter/material.dart';

import '../../core/js.dart';
import '../app_state.dart';
import '../theme.dart';
import 'common.dart';
import 'payments.dart';

/// A message with one button.
Future<void> appNotice(BuildContext context, {required String title, String? text, String button = 'حسناً'}) => showDialog<void>(
      context: context,
      barrierLabel: 'إغلاق',
      builder: (c) => Dialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(title, textAlign: TextAlign.center, style: ts(19, FontWeight.w800, navy)),
            if (text != null) ...[const SizedBox(height: 8), Flexible(child: SingleChildScrollView(child: Text(text, textAlign: TextAlign.center, style: ts(14, FontWeight.w500, textSub))))],
            const SizedBox(height: 18),
            SizedBox(width: double.infinity, child: AppButton(button, onTap: () => Navigator.pop(c))),
          ]),
        ),
      ),
    );

/// Arabic count of operations.
String opsCount(int n) => n == 1 ? 'عملية واحدة' : (n == 2 ? 'عمليتان' : (n <= 10 ? '$n عمليات' : '$n عملية'));

/// «n عمليات بانتظار الإرسال», only when something waits.
class PendingBar extends StatelessWidget {
  const PendingBar({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final kept = s.queued.waiting;
    final n = s.outbox.pendingCount + kept.length;
    if (n == 0) return const SizedBox.shrink();
    // refused, or waiting for more than a day: needs someone
    final stuck = s.outbox.ops.where((o) => o.failed || s.outbox.isStale(o)).length + kept.where((q) => str(q['error']).isNotEmpty).length;
    final failed = stuck > 0;
    // an edit is never sent again: only its answer is waited for
    final checking = kept.isEmpty && s.outbox.ops.every((o) => o.isEdit);
    // the phone's invoices page has no «لم تُزامن» tab: every list opens here
    const where = 'اضغط للمراجعة';
    return GestureDetector(
      onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const UnsyncedScreen())),
      child: Container(
        key: const Key('pending'),
        width: double.infinity,
        height: 30,
        alignment: Alignment.center,
        color: failed ? const Color(0xFFFEE2E2) : goldSoft,
        child: Text(failed ? '${opsCount(stuck)} لم تتزامن: $where' : (checking ? (s.outbox.ops.every((o) => o.isPurchase) ? 'قائمة شراء قيد التأكد' : 'تعديل فاتورة قيد التأكد') : '${opsCount(n)} بانتظار الإرسال'), maxLines: 1, style: ts(13, FontWeight.w800, failed ? const Color(0xFFB91C1C) : goldDark)),
      ),
    );
  }
}

/// A small selectable chip.
class ChoiceBox extends StatelessWidget {
  const ChoiceBox(this.label, {super.key, this.on = false, this.onTap, this.height = 36});
  final String label;
  final bool on;
  final VoidCallback? onTap;
  final double height;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap == null
            ? null
            : () {
                dropFrom(context);
                onTap!();
              },
        child: Opacity(
          opacity: onTap == null ? .4 : 1,
          child: Container(
            height: height,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(color: on ? navy : Colors.white, borderRadius: BorderRadius.circular(10), border: Border.all(color: on ? navy : border)),
            // as wide as its text, unless the parent stretches it
            child: Center(widthFactor: 1, child: FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1, style: ts(13.5, FontWeight.w800, on ? Colors.white : navy)))),
          ),
        ),
      );
}

class RoundButton extends StatelessWidget {
  const RoundButton(this.icon, {super.key, required this.label, this.onTap, this.color = navy, this.size = 40});
  final String icon, label;
  final VoidCallback? onTap;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: label,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Opacity(
            opacity: onTap == null ? .35 : 1,
            child: Container(
              width: size,
              height: size,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: soft, borderRadius: BorderRadius.circular(10), border: Border.all(color: border)),
              child: Ic(icon, size: 18, color: color),
            ),
          ),
        ),
      );
}
