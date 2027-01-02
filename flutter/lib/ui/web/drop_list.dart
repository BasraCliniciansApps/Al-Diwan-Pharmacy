// The app's drop-down (Saad 1/1/2027, 2/1/2027): it hangs UNDER the field that
// was tapped, joined to it and as wide as it, and never goes over it. Short of
// room, the page first scrolls the field up, then the list shrinks and scrolls;
// it stays above the keyboard and inside the screen.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'css.dart';

const _edge = Color(0xFF0F1C38), _line = Color(0xFFE2E8F0), _chosen = Color(0xFFDCE4F2);
const _row = 46.0;

BuildContext? _anchor;

/// A field says where it is before it opens its list.
void dropFrom(BuildContext context) => _anchor = context;

Rect? _anchorRect(BuildContext overlay) {
  final a = _anchor;
  if (a == null || !a.mounted) return null;
  final box = a.findRenderObject(), over = overlay.findRenderObject();
  if (box is! RenderBox || over is! RenderBox || !box.attached || !box.hasSize) return null;
  return box.localToGlobal(Offset.zero, ancestor: over) & box.size;
}

/// Scrolls the page under the open field until [need] fits below it.
Future<void> _makeRoom(BuildContext field, double need) async {
  final scroll = Scrollable.maybeOf(field, axis: Axis.vertical), box = field.findRenderObject();
  if (scroll == null || box is! RenderBox || !box.attached || !box.hasSize) return;
  final view = View.of(field);
  final media = MediaQueryData.fromView(view);
  final port = scroll.context.findRenderObject();
  final top = box.localToGlobal(Offset.zero).dy;
  final short = need - (media.size.height - media.padding.bottom - 4 - top - box.size.height);
  // never past the top of what scrolls
  final spare = port is RenderBox ? top - port.localToGlobal(Offset.zero).dy : top;
  final by = math.min(short, spare);
  final pos = scroll.position;
  final to = math.min(pos.pixels + by, pos.maxScrollExtent);
  if (by <= 0 || to <= pos.pixels) return;
  pos.jumpTo(to);
  await WidgetsBinding.instance.endOfFrame;
}

/// The frame of the drop-down around what [builder] gives; [wanted] is the
/// height it would take with room enough. [typing]: it has a field of its own,
/// so room is made for the keyboard too.
Future<T?> dropPanel<T>(BuildContext context, {required double wanted, required WidgetBuilder builder, bool typing = false}) async {
  final nav = Navigator.of(context);
  final anchor = _anchor != null && _anchor!.mounted ? _anchor! : context;
  _anchor = null;
  FocusManager.instance.primaryFocus?.unfocus();
  await _makeRoom(anchor, typing ? MediaQueryData.fromView(View.of(anchor)).size.height * .62 : math.min(wanted, 260));
  if (!anchor.mounted || !nav.mounted) return null;
  _anchor = anchor;
  final field = _anchorRect(nav.overlay!.context);
  _anchor = null;
  return nav.push<T>(RawDialogRoute<T>(
    barrierDismissible: true,
    barrierLabel: 'إغلاق القائمة',
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 90),
    pageBuilder: (c, _, _) => LayoutBuilder(builder: (c, size) {
      final media = MediaQuery.of(c);
      final bottom = size.maxHeight - math.max(media.padding.bottom, media.viewInsets.bottom) - 4;
      // a narrow button gets a list wide enough to read
      final at = field ?? Rect.fromLTWH(16, size.maxHeight * .3, size.maxWidth - 32, 0);
      final width = math.min(math.max(at.width, 220.0), size.maxWidth - 16);
      final left = (at.center.dx - width / 2).clamp(8.0, size.maxWidth - 8 - width);
      final room = math.max(bottom - at.bottom + 2, _row);
      final joined = field != null && width == at.width;
      const r = Radius.circular(12);
      final shape = BorderRadius.vertical(top: joined ? Radius.zero : r, bottom: r);
      return Stack(children: [
        if (joined)
          // squares the field's corners on the side the list is joined to
          Positioned(
            left: at.left,
            width: at.width,
            top: at.bottom - 12,
            height: 12,
            child: const IgnorePointer(
              child: DecoratedBox(decoration: BoxDecoration(color: Colors.white, border: Border.symmetric(vertical: BorderSide(color: _edge, width: 2)))),
            ),
          ),
        if (joined)
          Positioned.fromRect(
            rect: at,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border.all(color: _edge, width: 2),
                  borderRadius: const BorderRadius.vertical(top: r),
                ),
              ),
            ),
          ),
        Positioned(
          left: left,
          width: width,
          top: at.bottom - 2,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: math.min(room, 420)),
            child: Container(
              key: const Key('drop-panel'),
              foregroundDecoration: BoxDecoration(border: Border.all(color: _edge, width: 2), borderRadius: shape),
              decoration: BoxDecoration(color: Colors.white, borderRadius: shape, boxShadow: const [BoxShadow(color: Color(0x330F1C38), blurRadius: 14, offset: Offset(0, 5))]),
              clipBehavior: Clip.antiAlias,
              child: Material(type: MaterialType.transparency, child: Padding(padding: const EdgeInsets.all(2), child: builder(c))),
            ),
          ),
        ),
      ]);
    }),
  ));
}

/// One value from [options]; null when closed without choosing. Each row has the
/// key «[keyPrefix]-value».
Future<(T,)?> dropList<T>(BuildContext context, List<(T, String)> options, T now, String keyPrefix) {
  final search = options.length > 10;
  return dropPanel<(T,)>(context, wanted: options.length * _row + (search ? 52 : 4), typing: search, builder: (c) {
    var q = '';
    var shown = false;
    return StatefulBuilder(builder: (c, set) {
      final rows = [for (final o in options) if (q.isEmpty || o.$2.toLowerCase().contains(q)) o];
      return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (search)
          Padding(
            padding: const EdgeInsets.all(6),
            child: TextField(
              key: const Key('drop-search'),
              style: css(14.4, FontWeight.w400, _edge, 22),
              onChanged: (v) => set(() => q = v.trim().toLowerCase()),
              decoration: const InputDecoration(isDense: true, hintText: 'بحث', border: OutlineInputBorder()),
            ),
          ),
        Flexible(
          child: SingleChildScrollView(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (rows.isEmpty) Padding(padding: const EdgeInsets.all(12), child: Text('لا يوجد', textAlign: TextAlign.center, style: css(13.6, FontWeight.w400, _edge, 20))),
              for (final (k, label) in rows)
                Builder(builder: (row) {
                  final on = k == now;
                  // a long list opens on what is chosen
                  if (on && !shown) {
                    shown = true;
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (row.mounted) Scrollable.ensureVisible(row, alignment: .5);
                    });
                  }
                  return InkWell(
                    key: Key('$keyPrefix-$k'),
                    onTap: () => Navigator.pop(c, (k,)),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: _row),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(color: on ? _chosen : null, border: const Border(top: BorderSide(color: _line))),
                      child: Row(children: [
                        Expanded(child: Text(label, style: css(15, on ? FontWeight.w800 : FontWeight.w400, _edge, 22))),
                        if (on) const WebIc('lu_check', size: 18, color: _edge),
                      ]),
                    ),
                  );
                }),
            ]),
          ),
        ),
      ]);
    });
  });
}

/// A list of names or results that hangs under [child] while [show] is true,
/// over the page, no taller than what is left above the keyboard. [onOut]: a
/// touch anywhere else closes it.
class Hanging extends StatefulWidget {
  const Hanging({super.key, required this.show, required this.list, required this.child, this.onOut, this.outKey});
  final bool show;
  final Widget child;
  final WidgetBuilder list;
  final VoidCallback? onOut;
  final Key? outKey;
  @override
  State<Hanging> createState() => _HangingState();
}

class _HangingState extends State<Hanging> {
  final _link = LayerLink(), _ctl = OverlayPortalController();

  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.show && !_ctl.isShowing) _ctl.show();
      if (!widget.show && _ctl.isShowing) _ctl.hide();
    });
    return LayoutBuilder(
      builder: (_, size) => OverlayPortal(
        controller: _ctl,
        overlayChildBuilder: (c) => Stack(children: [
          if (widget.onOut != null) Positioned.fill(child: GestureDetector(key: widget.outKey, behavior: HitTestBehavior.opaque, onTap: widget.onOut)),
          Positioned(
            width: size.maxWidth,
            child: CompositedTransformFollower(
              link: _link,
              showWhenUnlinked: false,
              targetAnchor: Alignment.bottomLeft,
              followerAnchor: Alignment.topLeft,
              child: Material(type: MaterialType.transparency, child: underField(context, Builder(builder: widget.list))),
            ),
          ),
        ]),
        child: CompositedTransformTarget(link: _link, child: widget.child),
      ),
    );
  }
}

/// [list] under [field]: as tall as the room above the keyboard, then it scrolls.
Widget underField(BuildContext field, Widget list) => Builder(builder: (c) {
      final media = MediaQuery.of(c);
      final box = field.mounted ? field.findRenderObject() : null;
      var room = media.size.height;
      if (box is RenderBox && box.attached && box.hasSize) {
        room = media.size.height - math.max(media.viewInsets.bottom, media.padding.bottom) - box.localToGlobal(Offset(0, box.size.height)).dy - 4;
      }
      return ConstrainedBox(constraints: BoxConstraints(maxHeight: math.max(room, _row)), child: list);
    });
