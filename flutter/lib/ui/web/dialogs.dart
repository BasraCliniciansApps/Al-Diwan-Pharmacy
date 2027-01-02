// The web's centred dialogs (SweetAlert in .dw-pop): an alert with one
// «حسناً», and a question with a box to type in under a navy title.
import 'package:flutter/material.dart';

import 'css.dart';
import 'header.dart' show WebOrnament;
import 'progress.dart';

/// The web's top line of a dialog: navy, and gold at its start (.dw-pop).
class DialogTop extends StatelessWidget {
  const DialogTop({super.key});
  @override
  Widget build(BuildContext context) => SizedBox(
        height: 4,
        child: Row(children: [const Expanded(flex: 1, child: ColoredBox(color: wGold)), Expanded(flex: 2, child: Container(color: wNavy))]),
      );
}

/// [vw]: the popup's width as a share of the screen (Swal width 'min(94vw, …)').
Widget webDialogFrame(BuildContext c, Widget child, {double? vw}) => Center(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: vw == null ? 16 : MediaQuery.sizeOf(c).width * (1 - vw) / 2),
        child: Material(
          color: Colors.white,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
          child: child,
        ),
      ),
    );

Widget webDialogButton(String label, Color bg, Color fg, VoidCallback onTap, {Key? key}) =>
    Box(key: key, height: 46, color: bg, radius: 12, onTap: onTap, child: Text(label, style: css(15.2, FontWeight.w800, fg, 22.8)));

Future<T?> _show<T>(BuildContext context, Widget Function(BuildContext) page) => showGeneralDialog<T>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'إغلاق',
      barrierColor: const Color(0x66000000),
      transitionDuration: const Duration(milliseconds: 150),
      pageBuilder: (c, _, _) => page(c),
    );

/// A swal with one «حسناً» (Swal.fire({icon, title, text})), in the middle of
/// the screen as the web draws it. [info]: the blue «i», else the warning.
/// [measured]: the text as .dw-text is measured (14 px on 24.5, 18 px over
/// the button); the other alerts keep the size they were approved with.
Future<void> webAlert(BuildContext context, String title, {String? text, bool info = false, bool measured = false, bool success = false}) {
  if (success) reportOp(OpEnd.ok);
  return _show<void>(
      context,
      (c) => webDialogFrame(
        c,
        Column(key: const Key('alert'), mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const DialogTop(),
          const SizedBox(height: 14),
          Center(
            child: Container(
              width: 76,
              height: 76,
              decoration: BoxDecoration(color: success ? const Color(0xFFEAF7E3) : (info ? const Color(0xFFE8EEFC) : const Color(0xFFFDF3D8)), borderRadius: BorderRadius.circular(16)),
              // [success]: the web's green tick (icon: 'success')
              child: Center(child: success ? const WebIc('lu_circle_check', size: 52, color: Color(0xFFA5DC86)) : (info ? const WebIc('lu_info', size: 52, color: Color(0xFF3FC3EE)) : const WebIc('lu_triangle_alert', size: 52, color: Color(0xFFF8BB86)))),
            ),
          ),
          const SizedBox(height: 12),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 10), child: Text(title, textAlign: TextAlign.center, style: css(16.8, FontWeight.w800, wPop, 25.2))),
          if (text != null) Padding(padding: const EdgeInsets.fromLTRB(10, 8, 10, 0), child: Text(text, textAlign: TextAlign.center, style: measured ? css(14, FontWeight.w400, wSub, 24.5) : css(14.4, FontWeight.w400, wSub, 25.2))),
          SizedBox(height: measured && text != null ? 18 : 24),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 10), child: webDialogButton('حسناً', wPop, Colors.white, () => Navigator.pop(c), key: const Key('alert-ok'))),
          const SizedBox(height: 14),
        ]),
      ),
    );
}

/// A swal with an input under a navy title (.dw-pop .dw-title): the text typed,
/// or null for the cancel button. [label]: the web's inputLabel, above the box;
/// [text]: its html, a line above the box. [check] refuses a value with a reason.
Future<String?> webInput(BuildContext context,
    {required String title,
    String? label,
    InlineSpan? text,
    Widget? note,
    String value = '',
    required String confirm,
    String cancel = 'إلغاء',
    String keyPrefix = 'input',
    String hint = '',
    double gap = 18,
    bool bar = false,
    bool number = true,
    TextDirection? dir,
    String? Function(String)? check}) {
  return _show<String>(
    context,
    (ctx) => _Owned(
      value: value,
      builder: (ctx, c, bad, set) {
        void done() {
          final why = check?.call(c.text);
          if (why != null) return set(why);
          Navigator.pop(ctx, c.text);
        }

        return webDialogFrame(
          ctx,
          Column(key: Key('$keyPrefix-dialog'), mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(
              // box-shadow: inset 0 -3px 0 navy, inset 0 -4.5px 0 gold .85: a 1.5 px gold line 3 px above the edge
                decoration: const BoxDecoration(color: wNavy, border: Border(bottom: BorderSide(color: wNavy, width: 3))),
              child: DecoratedBox(position: DecorationPosition.foreground, decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xD9F4B73F), width: 1.5))), child: CustomPaint(
                painter: const WebOrnament(),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 19.8),
                  child: Text(title, textAlign: TextAlign.start, style: cssRuqaa(19.2, Colors.white, 28.4)),
                ),
              )),
            ),
            if (label != null) ...[
              const SizedBox(height: 32),
              Padding(padding: const EdgeInsets.symmetric(horizontal: 10), child: Text(label, textAlign: TextAlign.center, style: css(16, FontWeight.w400, wText, 24))),
            ] else if (text != null) ...[
              const SizedBox(height: 18),
              Padding(padding: const EdgeInsets.symmetric(horizontal: 10), child: Text.rich(text, textAlign: TextAlign.center, style: css(14, FontWeight.w400, wSub, 24.5))),
              // a block of its own under the words (the web's <br><small>): at the start edge
              if (note != null) Padding(padding: const EdgeInsets.symmetric(horizontal: 10), child: note),
            ] else
              SizedBox(height: gap),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: SizedBox(
                height: 46,
                child: TextField(
                  key: Key('$keyPrefix-input'),
                  controller: c,
                  autofocus: true,
                  keyboardType: number ? TextInputType.number : TextInputType.text,
                  textDirection: dir,
                  textAlignVertical: TextAlignVertical.center,
                  expands: true,
                  maxLines: null,
                  style: css(16, FontWeight.w400, wNavy),
                  onSubmitted: (_) => done(),
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: hint.isEmpty ? null : hint,
                    hintTextDirection: dir,
                    hintStyle: css(16, FontWeight.w400, const Color(0xFF757575)),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14),
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: bar && bad != null ? const Color(0xFFF27474) : wSoftLine)),
                    focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: wNavy, width: 1.5)),
                  ),
                ),
              ),
            ),
            // [bar]: Swal's own validation message, a grey bar with its «!» under the box
            if (bad != null && bar)
              Container(
                key: Key('$keyPrefix-why'),
                margin: const EdgeInsets.fromLTRB(10, 16, 10, 0),
                height: 44,
                color: const Color(0xFFF0F0F0),
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  const SizedBox(width: 10),
                  Container(width: 24, height: 24, decoration: const BoxDecoration(color: Color(0xFFF27474), shape: BoxShape.circle), child: Center(child: Text('!', style: css(16, FontWeight.w700, Colors.white, 20)))),
                  const SizedBox(width: 10),
                  Text(bad, style: css(16, FontWeight.w300, const Color(0xFF666666), 24)),
                ]),
              )
            else if (bad != null)
              Padding(padding: const EdgeInsets.only(top: 6), child: Text(bad, textAlign: TextAlign.center, style: css(13.6, FontWeight.w700, wRed, 20))),
            const SizedBox(height: 18),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(children: [
                Expanded(child: webDialogButton(cancel, const Color(0xFFEEF1F6), wSec, () => Navigator.pop(ctx), key: Key('$keyPrefix-back'))),
                const SizedBox(width: 8),
                Expanded(child: webDialogButton(confirm, wPop, Colors.white, done, key: Key('$keyPrefix-ok'))),
              ]),
            ),
            const SizedBox(height: 14),
          ]),
        );
      },
    ),
  );
}

/// The box's controller lives as long as the dialog (its closing too).
class _Owned extends StatefulWidget {
  const _Owned({required this.value, required this.builder});
  final String value;
  final Widget Function(BuildContext, TextEditingController, String? bad, void Function(String? bad) set) builder;
  @override
  State<_Owned> createState() => _OwnedState();
}

class _OwnedState extends State<_Owned> {
  late final c = TextEditingController(text: widget.value);
  String? bad;

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, c, bad, (b) => setState(() => bad = b));
}
