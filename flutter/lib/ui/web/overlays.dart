// The web's pop-ups as they look on a phone: the bottom question sheet and the
// top toast (swal-skin.js, style.css .dw-*), and the «⋯» menu (hdtools.js).
import 'dart:async';

import 'package:flutter/material.dart';

import 'css.dart';

enum SheetKind { danger, warning, info, question }

/// The bottom sheet of every question. Returns 'ok', 'deny' or null.
Future<String?> webSheet(BuildContext context, {required SheetKind kind, required String title, String? text, Widget? body, required String confirm, String? cancel, String? deny, String? denyIcon, String? confirmIcon, bool icon = true, String? symbol}) =>
    showGeneralDialog<String>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'إغلاق',
      barrierColor: const Color(0x66000000),
      transitionDuration: const Duration(milliseconds: 180),
      transitionBuilder: (c, a, _, child) => SlideTransition(position: Tween(begin: const Offset(0, .15), end: Offset.zero).animate(a), child: FadeTransition(opacity: a, child: child)),
      pageBuilder: (c, _, _) {
        final (soft, ink, kindSign) = switch (kind) {
          SheetKind.danger => (wRedSoft, wRed, 'lu_triangle_alert'),
          SheetKind.warning => (wAmberSoft, const Color(0xFFB45309), 'lu_triangle_alert'),
          SheetKind.info => (const Color(0xFFCCFBF1), const Color(0xFF0F766E), 'lu_info'),
          SheetKind.question => (wAmberSoft, const Color(0xFFB45309), 'lu_circle_question_mark'),
        };
        final sign = symbol ?? kindSign;
        Widget button(String label, Color bg, Color fg, String result, {String? lead}) => Box(
              height: 48,
              color: bg,
              radius: 12,
              onTap: () => Navigator.pop(c, result),
              child: LayoutBuilder(builder: (context, box) {
                final style = css(15.2, FontWeight.w800, fg, 22.8);
                final row = Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  if (lead != null) ...[WebIc(lead, size: 18.23, color: fg), const SizedBox(width: 6)],
                  Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: style)),
                ]);
                if (lead == null) {
                  // a label too long for its half: on two lines, as the web's
                  final wide = TextPainter(text: TextSpan(text: label, style: style), textDirection: TextDirection.rtl, maxLines: 1)..layout();
                  final fits = wide.width + 32 <= box.maxWidth;
                  wide.dispose();
                  if (fits) return row;
                  return Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Text(label, textAlign: TextAlign.center, maxLines: 2, style: style.copyWith(height: 19 / 15.2)));
                }
                final wide = TextPainter(text: TextSpan(text: label, style: style), textDirection: TextDirection.rtl, maxLines: 1)..layout();
                final need = wide.width + 18.23 + 6 + 32;   // the web's 16px of padding each side
                wide.dispose();
                if (need <= box.maxWidth) return row;
                // too narrow (360px): the web lets the words go to a second line, the icon with the first
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text.rich(
                    TextSpan(children: [
                      WidgetSpan(alignment: PlaceholderAlignment.middle, child: Padding(padding: const EdgeInsetsDirectional.only(end: 6), child: WebIc(lead, size: 18.23, color: fg))),
                      TextSpan(text: label),
                    ]),
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    style: style,
                  ),
                );
              }),
            );
        final main = button(confirm, kind == SheetKind.danger ? wRed : wPop, Colors.white, 'ok', lead: confirmIcon);
        final ghost = cancel == null ? null : button(cancel, const Color(0xFFEEF1F6), wSec, '');
        final denied = deny == null ? null : button(deny, wRedSoft, wRed, 'deny', lead: denyIcon);
        return Align(
          alignment: Alignment.bottomCenter,
          child: Material(
            type: MaterialType.transparency,
            child: Container(
              width: MediaQuery.sizeOf(c).width * .94,
              constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * .9),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
                boxShadow: [cssShadow(const Color(0x610A1428), 0, 22, 60)],
              ),
              child: Stack(children: [
                Positioned(top: 8, left: 0, right: 0, child: Center(child: Container(width: 40, height: 4, decoration: BoxDecoration(color: wSoftLine, borderRadius: BorderRadius.circular(2))))),
                Padding(
                  padding: EdgeInsets.fromLTRB(10, 14, 10, 14 + MediaQuery.paddingOf(c).bottom),
                  child: SingleChildScrollView(
                    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Row(children: [
                        // a question asked with no icon keeps the icon's room empty
                        if (icon) Box(width: 44, height: 44, color: soft, radius: 12, child: WebIc(sign, size: 24, color: ink)) else const SizedBox(width: 44),
                        const SizedBox(width: 12),
                        Expanded(child: Text(title, style: css(16.8, FontWeight.w800, wPop, 25.2))),
                      ]),
                      if (text != null || body != null)
                        Padding(padding: const EdgeInsets.only(top: 12), child: body ?? Text(text!, style: css(14, FontWeight.w400, wSub, 24.5))),
                      const SizedBox(height: 16),
                      if (deny == null)
                        Row(children: [
                          Expanded(flex: 207, child: main),
                          if (ghost != null) ...[const SizedBox(width: 12), Expanded(flex: 148, child: ghost)],
                        ])
                      else ...[
                        main,
                        const SizedBox(height: 12),
                        Row(children: [Expanded(child: denied!), const SizedBox(width: 12), Expanded(child: ghost ?? const SizedBox())]),
                      ],
                    ]),
                  ),
                ),
              ]),
            ),
          ),
        );
      },
    ).then((v) => v == '' ? null : v);

OverlayEntry? _toast;
Timer? _toastTimer;

void _dropToast() {
  _toastTimer?.cancel();
  _toastTimer = null;
  final e = _toast;
  _toast = null;
  if (e != null && e.mounted) e.remove();
}

/// The white notice under the status bar.
/// The camera window takes the notices into its own bar while it is open
/// (data.js bcNote). It returns false to let one through.
bool Function(String text, SheetKind kind)? webToastSink;

/// [sub]: the swal's text under its title (a long toast, .dw-t-long).
void webToast(BuildContext context, String text, {SheetKind kind = SheetKind.info, int ms = 2600, String? sub}) {
  _dropToast();
  if (webToastSink?.call(text, kind) ?? false) return;
  final long = text.length > 34 || sub != null;
  final (icon, ink) = switch (kind) {
    SheetKind.danger => ('lu_circle_x', wRed),
    SheetKind.warning => ('lu_triangle_alert', const Color(0xFFB45309)),
    SheetKind.info => ('lu_info', const Color(0xFF0F766E)),
    SheetKind.question => ('lu_circle_question_mark', const Color(0xFFB45309)),
  };
  final entry = OverlayEntry(
    builder: (c) => Positioned(
      top: MediaQuery.paddingOf(c).top + 8,
      left: 0,
      right: 0,
      child: IgnorePointer(
        child: Center(
          child: Material(
            type: MaterialType.transparency,
            child: Container(
              width: long ? 340 : null,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(long ? 16 : 999),
                border: Border.all(color: wLine),
                boxShadow: [cssShadow(const Color(0x0F0F1C38), 0, 1, 2)],
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                WebIc(icon, size: 24, color: ink),
                const SizedBox(width: 8),
                Flexible(
                  child: sub == null
                      ? Text(text, style: css(16.8, FontWeight.w700, wText, 25.2))
                      : Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                          Text(text, style: css(16.8, FontWeight.w700, wText, 25.2)),
                          Text(sub, style: css(14.4, FontWeight.w400, wSub, 22)),
                        ]),
                ),
              ]),
            ),
          ),
        ),
      ),
    ),
  );
  _toast = entry;
  // a navigator's own context has its overlay below it, not above
  (Overlay.maybeOf(context, rootOverlay: true) ?? Navigator.of(context, rootNavigator: true).overlay!).insert(entry);
  _toastTimer = Timer(Duration(milliseconds: ms), _dropToast);
}

/// Called when the screen that showed a toast goes away.
void webToastClear() => _dropToast();

class MenuItem {
  const MenuItem(this.label, this.icon, this.onTap);
  final String label, icon;
  final VoidCallback onTap;
}

/// «⋯»: the grid of pages, and signing out.
Future<void> webMenu(BuildContext context, List<MenuItem> items, {required VoidCallback onSignOut}) => showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'إغلاق',
      barrierColor: const Color(0x73000000),
      transitionDuration: const Duration(milliseconds: 180),
      transitionBuilder: (c, a, _, child) => SlideTransition(position: Tween(begin: const Offset(0, .2), end: Offset.zero).animate(a), child: FadeTransition(opacity: a, child: child)),
      pageBuilder: (c, _, _) {
        void run(VoidCallback f) {
          Navigator.pop(c);
          f();
        }

        final rows = <List<MenuItem>>[for (var i = 0; i < items.length; i += 4) items.sublist(i, i + 4 > items.length ? items.length : i + 4)];
        return Align(
          alignment: Alignment.bottomCenter,
          child: Material(
            type: MaterialType.transparency,
            child: Container(
              width: double.infinity,
              constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * .85),
              decoration: const BoxDecoration(color: Colors.white, borderRadius: BorderRadius.vertical(top: Radius.circular(16)), border: Border(top: BorderSide(color: Color(0x99D4AF37)))),
              padding: EdgeInsets.fromLTRB(14, 7, 14, 14 + MediaQuery.paddingOf(c).bottom),
              child: SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Padding(padding: const EdgeInsets.only(top: 2, bottom: 10), child: Container(width: 40, height: 4, decoration: BoxDecoration(color: const Color(0xFFDDDDDD), borderRadius: BorderRadius.circular(2)))),
                  for (var r = 0; r < rows.length; r++)
                    Padding(
                      padding: EdgeInsets.only(top: r == 0 ? 0 : 8),
                      // a grid row is as tall as its tallest tile (a two-line name)
                      child: IntrinsicHeight(
                        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          for (var i = 0; i < 4; i++) ...[
                            if (i > 0) const SizedBox(width: 8),
                            Expanded(
                              child: i >= rows[r].length
                                  ? const SizedBox()
                                  : Box(
                                      color: const Color(0xFFF7F5EE),
                                      radius: 12,
                                      alignment: Alignment.topCenter,
                                      padding: const EdgeInsets.fromLTRB(1, 10, 1, 10),
                                      onTap: () => run(rows[r][i].onTap),
                                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                                        SizedBox(height: 25, child: Center(child: WebIc(rows[r][i].icon, size: 20, color: const Color(0xFF8A6D1A)))),
                                        const SizedBox(height: 5),
                                        Text(rows[r][i].label, maxLines: 2, textAlign: TextAlign.center, style: css(12, FontWeight.w700, const Color(0xFF333333), 14)),
                                      ]),
                                    ),
                            ),
                          ],
                        ]),
                      ),
                    ),
                  const SizedBox(height: 10),
                  Box(
                    height: 44,
                    color: const Color(0xFFFDECEC),
                    radius: 12,
                    onTap: () => run(onSignOut),
                    child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      const WebIc('hd_out', size: 20, color: wRed),
                      const SizedBox(width: 8),
                      Text('تسجيل الخروج', style: css(12.8, FontWeight.w700, wRed)),
                    ]),
                  ),
                ]),
              ),
            ),
          ),
        );
      },
    );

/// «طريقة الطباعة» (pos2.js p2AskMode, as inside the Android app): 'pdf',
/// 'normal', 'thermal', 'thermal-usb', or null when given up.
Future<String?> webPrintModes(BuildContext context) => webChoices(context, const [
      ('pdf', 'lu_file_text', 'ملف PDF', 'حفظ الفاتورة كملف PDF'),
      ('normal', 'lu_printer', 'طابعة عادية', 'طباعة A4 عبر نافذة الطباعة'),
      ('thermal', 'lu_receipt_text', 'طابعة حرارية — بلوتوث', 'طباعة إيصال عبر البلوتوث'),
      ('thermal-usb', 'lu_receipt_text', 'طابعة حرارية — USB', 'طباعة إيصال عبر كابل OTG'),
    ]);

/// The same sheet with the choices of the caller: key, icon, title, about.
Future<String?> webChoices(BuildContext context, List<(String, String, String, String)> modes) => showGeneralDialog<String>(

      context: context,
      barrierDismissible: true,
      barrierLabel: 'إغلاق',
      barrierColor: const Color(0x66000000),
      transitionDuration: const Duration(milliseconds: 180),
      transitionBuilder: (c, a, _, child) => SlideTransition(position: Tween(begin: const Offset(0, .15), end: Offset.zero).animate(a), child: FadeTransition(opacity: a, child: child)),
      pageBuilder: (c, _, _) {
        Widget mode(String k, String icon, String title, String about) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: GestureDetector(
                key: Key('mode-$k'),
                behavior: HitTestBehavior.opaque,
                onTap: () => Navigator.pop(c, k),
                child: Container(
                  height: 77.22,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFFD8DEE9))),
                  child: Row(children: [
                    Box(width: 40, height: 40, color: wNavy, radius: 12, child: WebIc(icon, size: 22, color: Colors.white)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(title, maxLines: 1, style: css(16, FontWeight.w800, wNavy, 28)),
                        const SizedBox(height: 2),
                        Text(about, maxLines: 1, overflow: TextOverflow.ellipsis, style: css(12.48, FontWeight.w600, wMute, 21.216)),
                      ]),
                    ),
                  ]),
                ),
              ),
            );
        return Align(
          alignment: Alignment.bottomCenter,
          child: Material(
            type: MaterialType.transparency,
            child: Container(
              width: MediaQuery.sizeOf(c).width * .94,
              constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * .9),
              decoration: BoxDecoration(color: Colors.white, borderRadius: const BorderRadius.vertical(top: Radius.circular(26)), boxShadow: [cssShadow(const Color(0x610A1428), 0, 22, 60)]),
              child: Stack(children: [
                Positioned(top: 8, left: 0, right: 0, child: Center(child: Container(width: 40, height: 4, decoration: BoxDecoration(color: wSoftLine, borderRadius: BorderRadius.circular(2))))),
                Padding(
                  padding: EdgeInsets.fromLTRB(10, 14, 10, 14 + MediaQuery.paddingOf(c).bottom),
                  child: SingleChildScrollView(
                    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Padding(padding: const EdgeInsets.only(right: 56), child: Text('طريقة الطباعة', style: css(16.8, FontWeight.w800, wPop, 25.2))),
                      const SizedBox(height: 12),
                      for (final m in modes) mode(m.$1, m.$2, m.$3, m.$4),
                      const SizedBox(height: 6),
                      Row(children: [
                        Expanded(flex: 207, child: Box(key: const Key('mode-cancel'), height: 48, color: const Color(0xFFEEF1F6), radius: 12, onTap: () => Navigator.pop(c), child: Text('إلغاء', style: css(15.2, FontWeight.w800, wSec, 22.8)))),
                        const SizedBox(width: 12),
                        const Expanded(flex: 148, child: SizedBox()),
                      ]),
                    ]),
                  ),
                ),
              ]),
            ),
          ),
        );
      },
    );
