#!/usr/bin/env python3
"""The gate of the invoices page and the header: states bill_* and head_* at
w360, w400 and w411. It FAILS when a control or a text of the web is more than
2 px off or missing in the app, or a region differs in more pixels than its limit.

  python3 flutter/parity/audit/gate.py WEB_DIR APP_DIR OUT_DIR

Controls (button, input, summary): some box of the app has all four edges within
2 px. Texts: the same words, left, right and middle within 2 px. What is allowed
to differ is listed in EXCEPT, each with why.

The invoices page itself follows Saad's own design on the phone (28/12/2026):
a bar at the bottom in place of the tab strip, the state in each card's corner,
the receipt in a framed pop-up, no «معاينة الفاتورة» or «لم تُزامن» tab. So in
the states of the page (PAGE) only the header is held to the web; the sheets
drawn over it (delete, pay, print choices, the header's search and menu) still
are, whole. DROPPED states have nothing on the phone to compare.
"""
import json
import os
import re
import sys

from PIL import Image, ImageChops

WEB, APP, OUT = sys.argv[1:4]
MAX_PX = 2
THRESHOLD = 40
SIZES = ('w360', 'w400', 'w411')
GATED = re.compile(r'^(bill_|head_|in_|lg_|hb_|rt_|py_|bn_|gf_|bl_|un_|xf_|ex_|sm_|dt_|sp_|pl_|im_|st_|it_|ie_)')

# (state pattern, pattern over «kind:words», most px off (None: any, or missing), why)
EXCEPT = [
    ('^it_(owner|bottom)$', r'^(text|control):(−|\+|3 عبوة \+ 4 شريط)$', None, 'the count itself in Saad\'s packs-and-parts design: «3 عبوة» big and «+ 4 جزء» small on one line with the pencil, the − and + narrower'),
    ('^it_(owner|bottom)$', r'^(text|control):', 32, 'the pharmacist\'s count in Saad\'s packs-and-parts design (31/12/2026): the count and its pencil take one line where the web\'s takes two, so all under it sits 30 px higher'),
    ('^it_(owner|seller)$', r'^text:(متوفر \(3 \+ 4\)|Tablet)$', None, 'packs and parts in Saad\'s design (31/12/2026, web-differences.md §1): «متوفر (3+4)» with the packs big and the parts small, a narrower tag, so the form\'s tag beside it sits a few px along'),
    ('^st_', r'^text:3\+4$', 3, 'packs and parts in Saad\'s design (31/12/2026, web-differences.md §1): the parts smaller, so «3+4» is a little narrower, centred where the web\'s is'),
    ('^w360_it_merge_search$', r'.', 3, 'at 360 px each result takes four lines of small text, each laid on whole pixels by Flutter: the third result sits up to 3 px higher'),
    ('^w360_it_', r'^(control|text):(تعديل الصنف|منتهي / تالف|مناقلة|إرجاع لمذخر|حذف الصنف)$', 19, 'at 360 px the web\'s four action buttons and «حذف الصنف» are wider than the pharmacist box and stick out 18 px past its edge; the app keeps them inside the box (web-differences.md)'),
    ('^it_plain$', r'^(control|text):نفاذ$', 36, 'the last receipt\'s first line fills its box to within 2 px: Chrome sends «2,000» to the second line, Flutter keeps it on the first, so the small «نفاذ» button sits one word further along'),
    ('^it_', r'^text:تُباع بالتجزئة: بسعر$', 9, 'the web\'s words around its two bold parts are one box from «تُباع» to «بسعر»; the app\'s line is one text, its words where the web\'s are (side by side)'),
    ('^it_', r'^text:إرجاع لمذخر$', 3.7, 'the web keeps the emoji\'s variation selector (U+FE0F) before the words, which Chrome draws 3.6 px wide; the words themselves sit where the web\'s do'),
    ('^it_merge_confirm$', r'^text:', 2.6, 'Flutter lays each line on whole pixels (21.2 px lines are 21): the three boxes of the confirmation end 2 px shorter, so the sheet starts 2 px lower'),
    ('^st_', r'^text:Sample ', 3, 'the card\'s Latin item name: the phone\'s Tajawal Latin letters are a little wider than Chrome\'s; the app takes back most of it (letter spacing), so the name breaks into the same lines; within 3 px'),
    ('^w411_st_(filter|search)_none$', r'^control:مسح (الفلاتر|البحث)$', 2.5, 'at 411 px the page\'s middle falls on a half pixel: the button sits 2 px aside, its size the same'),
    ('^st_', r'^text:FiSH baby Clean wipes Perfume Free$', None, 'a name longer than two lines: Chrome reports the clipped third line too, the phone the two it draws (with «…»)'),
    ('^(?!pl_|sp_|hb_hub)', r'^(control|text):(‹ كل السجلات|(سجل الطلبيات|الكشف الشهري والسنوي للحسابات|المردود للمذاخر|متابعة فواتير المردود|المردود غير المقطوع|ما لم يُقتطع من الكشوف|التسديد والحسابات|المقبوض والمسدَّد والخصم والأرصدة|البونص|المواد المجانية وربحها|سجل ربط البونص|ربط البونص المستلم بقوائمه|سجل توحيد الوارد|توحيد أسماء مواد الوارد وربطها بالمخزن|المناقلة بين الصيدليات|كشف لكل صيدلية|المنتهي والتالف|خسارة ما لم يُبَع|الملخص المالي|جداول الملخص المالي|الربح والنمو والحساب الختامي)$)', None, 'registers on the phone (Saad, 31/12): no «‹ كل السجلات», the «السجلات» tab goes back; the name large at the right with its icon'),
    ('^sm_', r'^text:نتائج السنة', None, 'the results table is headed «نتائج السنة» alone (Saad, 1/1/2027); the web adds the method'),
    ('^pl_', r'^(control:button$|text:FiSH baby)', 6, 'the report\'s narrow close button, and a long name cut at its end: within 6 px'),
    ('^pl_report$', r'مسحوبات', None, 'the app names this tab and its report «حركات المواد», the owner\'s wish'),
    ('.', r'^text:الفواتير$', 3, 'the page title in Aref Ruqaa: Flutter draws the word 2.5 px wider than Chrome, from the same left edge'),
    ('^bill_sync_item$', r'^text:(INV-1ABC-0001|السبب)', None, 'other data: the app lists only sales made on this phone, so the state is a fresh refused sale with its own number and reason'),
    ('^(lg|dt)_open', r'^text:مبلغ الاسترجاع$', 3, 'Chrome draws these two words in Tajawal 800 3.3 px wider than Flutter, from the same right edge (every other label in the sheet matches)'),
    ('^rt_', r'^text:تسجيل مردود$', 5, 'the «＋» before the words is a wider glyph in Chrome\'s fallback font: the words sit a few px apart, the button the same'),
    ('^(xf|ex)_', r'^text:(مناقلة|صيدلية|تسجيل منتهي / تالف)$', 3, 'the «＋» before the words is a wider glyph in Chrome\'s fallback font: the words sit a few px apart, the button the same'),
    ('^(xf|ex|dt)_open$', r'^text:', 3, 'the item table in the pop-up: the app draws each row with a line of its own (Chrome\'s rows share theirs), and the popup sits in the middle: its rows and the note under them land up to 2.6 px apart'),
    ('^dt_open$', r'^text:(\||30 \| Tablet)$', 12.5, 'at 400 px the item\'s name «Sample Retail 500mg | 30 | Tablet | SAMPLE» fills its column to a fraction of a px: Chrome breaks it before «30», Flutter (measuring the words a fraction narrower) after it; the same words over the same two lines'),
    ('^w360_dt_list$', r'^(text|control):', 34, 'at 360 px the web breaks «إجمالي مستحقات المذاخر», its amount and «N مذخر» over two lines; Saad wants them on one line (30/12/2026): the words a little smaller, the card a line shorter, so all under it sits higher'),
    ('^ex_open$', r'^text:FiSH baby Clean wipes Perfume Free$', None, 'that item name itself: two lines in Chrome at 360 px, one in Flutter (see the next line)'),
    ('^ex_open$', r'^(text|control):', 12.5, 'at 360 px the longest item name needs 0.2 px more than Chrome\'s column gives it, so Chrome breaks it over two lines; Flutter measures the same words a fraction narrower and keeps them on one line: the popup is a row (21 px) shorter, so all of it sits up to 12 px apart'),
    ('^un_(sel|selall)$', r'^(text|control):(\d+ محددة|توحيد المحدد|مسح)$', 70, 'the bar of the ticked rows is sticky at the bottom: the web\'s at the screen\'s bottom edge, the app\'s on its strip of tabs at the bottom (Saad\'s one change)'),
    ('^bl_', r'^control:button$', 17, 'the delete button is «🗑» on the web: the picture\'s browser has no emoji font and draws it empty (30 px); a phone draws the emoji, the app its trash icon (46 px)'),
    ('^sp_backfill$', r'^text:• :', None, 'the web\'s list box as one text without its bold names; the app draws one line per item, each compared by its name'),
    ('^(rt_edit|py_form|sp_add|sp_add_none|sp_edit|bn_req|bl_link|bl_change|un_apply|xf_pay|it_count$|cx_new|cx_edit)', r'^text:×$', None, 'the full page\'s close is the Lucide x icon in the app (the app\'s other full pages too), a «×» letter on the web'),
    ('^((lg|rt)_(un_)?|py_|xf_|ex_|dt_)open', r'^text:×$', 2.5, 'the close «×» is drawn in Chrome\'s monospace font (24 px wide), here in Tajawal (20 px): the same middle, 2 px narrower each side'),
    ('^lg_open_more$', r'^text:(SAMPLE|لم يُحدَّث)$', None, 'at 400 px the web breaks the «لم يُحدَّث» tag itself over two lines after «SAMPLE»; the phone keeps the tag whole on the next line (Saad: no words split over lines)'),
    ('^bill_sync_item$', r'^text:بدون اسم$', 3, 'other data: the invoice number before the name has other digits, so another width'),
    ('^hb_month', r'^text:شهر • |^text:سنة كاملة • ', 10, 'the folded options\' summary is cut with «…» at its end: Chrome reports the whole run\'s width past its box, the phone only what is drawn'),
    ('^hb_month_year', r'^text:', 3, 'a year table narrower than the page: Chrome shares the room left between its columns by its own rule (the month\'s column a little wider); the app by what each column would like, so a few columns sit up to 3 px apart'),
    ('^hb_month', r'^text:مردود غير مقطوع يخص هذا الشهر', None, 'the web\'s words around the bold amount are one text of two pieces; the phone draws the same line in three runs'),
    ('^rt_new_over$', r'^text:الكمية أكبر من المتاح للإرجاع في «', 5, 'a title of Arabic then «Sample Retail 500mg» in two lines: the same words break at the same place, but Chrome measures the first line\'s run of mixed directions up to 4.3 px narrower than it draws'),
    ('^py_form_sup_nosup$', r'^(text|control):', 6, 'Chrome squeezes the message box over the long form (a column too tall for the page shrinks its parts): 2 to 4.5 px less, so the fields under it sit that much higher'),
    ('^bn_req_none$', r'^(text|control):', 9, 'as in the payment form: Chrome squeezes the message box over the long form, more the narrower the page (2 to 7 px), so the fields under it sit that much higher'),
]
# region -> most % of pixels over THRESHOLD; (state, region) wins
LIMITS = {}

HEADER = 95
PAGE = re.compile(r'^bill_(search|none|bottom|cancelled|sync_item|debt|reports|reports_bottom|reports_empty|settings_open)$')
DROPPED = {'bill_prev_empty': 'the phone has no «معاينة الفاتورة» tab: the eye opens the receipt in a pop-up'}

# The incoming section (in_*) on the phone has its strip of tabs at the bottom
# (Saad, 29/12/2026: the one change; the rest is the web's). So the web's page
# below the strip (TABS_TOP..TABS_BOTTOM) is moved up by the strip's height, and
# the app's bar (BAR px at the bottom) hides what lies under it. «top» states
# are scrolled from the top of the page (or an element put where the content
# begins), «bottom» ones to its end: there the page ends above the bar, but the
# sticky search row still sits under the header. «dialog» states compare the
# sheet alone, which covers the page the same on both.
TABS_TOP, TABS_BOTTOM, BAR = 95.19, 158.19, 66
INCOMING = re.compile(r'^(in|lg|hb|rt|py|bn|gf|bl|un|xf|ex|sm|dt|sp|pl)_')
BOTTOM = re.compile(r'^(in_(new_bottom|table_bottom|totals|cash)|lg_(list|edit)_bottom|hb_(hub|month|month_year)_bottom|rt_(un_)?bottom|py_bal_bottom|bn_(all_)?bottom|gf_(new_|edit_)?bottom|bl_all_bottom|un_(all|sel)_bottom|xf_all_bottom|ex_all_bottom|sm_(bottom|mid|fin_bottom))$')
DIALOG = re.compile(r'^(im_(nosup|none|close|pick.*)|in_(ret|del|clear|save_.*)|lg_(open.*|seq|return|pay.*|cancel|delete|apply|sel_out|edit_cancel)|hb_month_(close|seq)|py_(open_.*|form_.*|del)|bn_(line.*|req_.*|imp_del)|gf_(save_.*|to_normal|start_ask|edit_del|edit_cancel)|bl_(link.*|change|unlink|del)|un_apply.*|xf_(open.*|del.*|pharm.*|pay.*|new_none)|ex_(open|del.*|new_none)|sm_fin_commit|dt_(pay.*|open)|sp_(add.*|edit|close|backfill)|rt_(open.*|un_open|cn.*|deduct|edit.*|del.*|new_(nosup|noamt|over|short)))$')
# a full sheet over the page (the web's .lg-ov .lg-card): compared as it is, unmoved
SHEET = re.compile(r'^(rt_new(_list|_bottom|_qty|_bon|_search|_closed)?|xf_new(_line|_line_bottom|_search)?|ex_new(_exp|_line|_line_bottom|_search)?|ex_edit(_bottom)?)$')


def clean(s):
    return re.sub(r'\s+', ' ', re.sub('[\u200e\u200f\u2066-\u2069\u202a-\u202e\ufe0f]', '', s)).strip()


def excepted(state, what, px, name=''):
    # a pattern that names a size (^w360_...) is matched against the shot's whole name
    return next((why for st, pat, most, why in EXCEPT
                 if re.search(st, name if st.startswith('^w') else state) and re.search(pat, what) and (most is None or (px is not None and px <= most))), None)


def placer(state, els, h):
    """How a web box lands on the phone: None when it is not compared."""
    # «استيراد فاتورة المذخر»: its sheet over the page is compared alone; its
    # review is a full page over everything (header and tabs too), unmoved
    if state == 'im_sheet':
        card = next((e['box'] for e in els if e.get('cls', '').split(' ')[0] == 'imp-sheet'), None)
        if not card:
            return lambda b: None
        return lambda b: b if b[1] >= card[1] - 1 else None
    if SHEET.match(state):
        card = next((e['box'] for e in els if e.get('cls', '').split(' ')[0] == 'lg-card'), None)
        if not card:
            return lambda b: None
        cx, cy, cw, ch = card
        return lambda b: b if b[1] >= cy - 1 and b[1] + b[3] <= cy + ch + 1 else None
    if DIALOG.match(state):
        pop = next((e['box'] for e in els if 'swal2-popup' in e.get('cls', '')), None)
        if not pop:
            return lambda b: None
        px, py, pw, ph = pop
        return lambda b: b if b[0] >= px - 1 and b[1] >= py - 1 and b[0] + b[2] <= px + pw + 1 and b[1] + b[3] <= py + ph + 1 else None
    if state == 'pl_report' or not INCOMING.match(state):
        return lambda b: b
    up = TABS_BOTTOM - TABS_TOP
    if state.startswith('pl_'):
        # the app's own search row (58 px) stands over the web's page
        return lambda b: b if b[1] + b[3] <= TABS_TOP + 1 else (None if b[1] < TABS_BOTTOM - 1 else [b[0], b[1] - up + 58, b[2], b[3]])
    # a page scrolled as far as it goes (its end in view) lies on the bar
    view = next((e['box'] for e in els if e['el'] == 'div#purchView'), None)
    at_end = view is not None and view[1] + view[3] < h - 1
    shift = -BAR if BOTTOM.match(state) or at_end else -up
    # the search row: where the web has it (sticky under the strip once scrolled)
    row = next((e['box'] for e in els if e.get('cls', '').split(' ')[0] == 'bill-add'), None)
    stuck = row is not None and abs(row[1] - TABS_BOTTOM) < 1.5

    def inside(b, r):
        return r is not None and r[1] - 1 <= b[1] and b[1] + b[3] <= r[1] + r[3] + 1

    def place(b):
        x, y, bw, bh = b
        if y + bh <= TABS_TOP + 1:
            return b
        if y < TABS_BOTTOM - 1:
            return None
        in_row = inside(b, row)
        # the row sits under the header when stuck; otherwise it goes with the page
        y2 = y + (-up if in_row and stuck else shift)
        # what the sticky row covers on the phone, and what the bar covers
        if stuck and not in_row and y2 < row[1] + row[3] - up - 1:
            return None
        if y2 + bh > h - BAR + 1:
            return None
        return [x, y2, bw, bh]
    return place


def geometry(els, app, w, h, header_only=False, place=lambda b: b):
    boxes = app['boxes']
    texts = [(clean(t), r) for t, r in app['texts']]
    off = []
    for e in els:
        moved = place(e['box'])
        if moved is None:
            continue
        dy = moved[1] - e['box'][1]
        e = dict(e, box=moved, **({'ink': [e['ink'][0], e['ink'][1] + dy, e['ink'][2], e['ink'][3]]} if 'ink' in e else {}))
        x, y, bw, bh = e['box']
        # only what can be seen: covered or half outside the screen is not compared
        if not e.get('shown') or x < 0 or y < 0 or x + bw > w + 1 or y + bh > h + 1:
            continue
        if header_only and y + bh > HEADER + 1:
            continue
        tag = e['el'].split('#')[0]
        name = clean(e.get('text', ''))[:40] or e['el']
        if tag in ('button', 'input', 'summary'):
            best = min((max(abs(x - a), abs(y - b), abs(x + bw - a - c), abs(y + bh - b - d)) for a, b, c, d in boxes), default=999)
            if best > MAX_PX:
                off.append((f'control:{name}', round(best, 1), e['box']))
        if 'ink' in e and tag not in ('input', 'option'):
            ix, iy, iw, ih = e['ink']
            words = clean(e['text'])
            if not words:
                continue
            # the web's «＋» glyph (at the right) is the plus icon on the phone: the words' left end
            plus = words.startswith('＋ ')
            if plus:
                words = words[2:]
                e = dict(e, text=e['text'].replace('＋ ', '', 1))
            # a name cut by its box (ellipsis): the web's ink runs on past it
            cut = ix + iw > x + bw + 1
            # cut at its start («…» on the left, an RTL box over LTR words): the words' end
            head = ix < x - 1
            if head:
                words = words[-12:]
                e = dict(e, text=words)
            # a child element inside (a <bdi> time) leaves a hole in the web's own text
            holes = '.*?'.join(re.escape(clean(p)) for p in re.split(r'\s{2,}', e['text']) if clean(p))
            found = [r for t, r in texts if holes and re.search(holes, t)]
            exact = [r for t, r in texts if t == words]
            if not found:
                off.append((f'text:{words[:40]}', None, e['ink']))
                continue
            # the app may draw a longer run that holds these words: then only its middle line is compared
            def edges(a, b, c, d):
                if plus:
                    return max(abs(ix - a), abs(iy + ih / 2 - b - d / 2))
                if cut:
                    return max(abs(ix - a), abs(iy + ih / 2 - b - d / 2))
                if head:
                    return max(abs(ix + iw - a - c), abs(iy + ih / 2 - b - d / 2))
                return max(abs(ix - a), abs(ix + iw - a - c), abs(iy + ih / 2 - b - d / 2))
            # words that wrap over lines of a longer run (a <bdi> part of a name): they must lie inside it
            def within(a, b, c, d):
                return max(0, a - ix, ix + iw - a - c, b - iy, iy + ih - b - d)
            best = min([edges(a, b, c, d) for a, b, c, d in exact]
                       + [min(abs(iy + ih / 2 - b - d / 2), within(a, b, c, d) if ih > 20 else 999) for t, (a, b, c, d) in texts if t != words and holes and re.search(holes, t)])
            if best > MAX_PX:
                off.append((f'text:{words[:40]}', round(best, 1), e['ink']))
    return off


# the colour check (added 31/12/2026, after a greyed sheet passed the gate)
TILE, TINT, TINT_SHARE = 24, 24, 2
# held to it from «بطاقة المادة» on; the screens Saad approved before it differ
# in colour where he chose so (the strip of tabs at the bottom, the invoices'
# own design) and are not yet listed square by square
COLOUR = re.compile(r'^(st|it)_')
TINTS = {
    # the same: the sheet under the count sits 30 px higher (its texts are
    # held above); behind the two pop-ups, the sheet the same
    'it_owner': 12, 'it_bottom': 8, 'it_del': 5, 'it_img': 5,
    # the navy title's star pattern is drawn from its own corner in each: the
    # stars sit a few px apart over the whole strip
    'it_count_plain': 3,
}


def tinted(web, app, tile):
    """% of the tile×tile squares whose mean colour differs by more than TINT
    in some channel."""
    cols, rows = web.width // tile, web.height // tile
    a = web.crop((0, 0, cols * tile, rows * tile)).resize((cols, rows), Image.BOX)
    b = app.crop((0, 0, cols * tile, rows * tile)).resize((cols, rows), Image.BOX)
    d = ImageChops.difference(a, b)
    r, g, bl = d.split()
    m = ImageChops.lighter(ImageChops.lighter(r, g), bl)
    over = sum(1 for v in m.tobytes() if v > TINT)
    return round(100 * over / max(1, cols * rows), 2)


def main():
    os.makedirs(OUT, exist_ok=True)
    failures, lines = [], ['| state | controls+texts off | header % | tabs % | body % | colour squares % |', '|---|---|---|---|---|---|']
    names = sorted(f[:-4] for f in os.listdir(WEB) if f.endswith('.png') and GATED.match(f.split('_', 1)[1]))
    for size in SIZES:
        if not any(n.startswith(size) for n in names):
            failures.append(f'{size}: no web pictures')
    for name in names:
        state = name.split('_', 1)[1]
        if state in DROPPED:
            lines.append(f'| {name} | not compared: {DROPPED[state]} | | | |')
            continue
        ap = os.path.join(APP, name + '.png')
        rp = os.path.join(APP, name + '.rects.json')
        if not (os.path.exists(ap) and os.path.exists(rp)):
            failures.append(f'{name}: no app picture')
            continue
        web = Image.open(os.path.join(WEB, name + '.png')).convert('RGB')
        app = Image.open(ap).convert('RGB').resize(web.size)
        spec = json.load(open(os.path.join(WEB, name + '.json'), encoding='utf-8'))
        w, h = spec['size']['width'], spec['size']['height']
        w, dpr = round(w), spec['size']['dpr']
        off = geometry(spec['elements'], json.load(open(rp, encoding='utf-8')), w, h, header_only=bool(PAGE.match(state)), place=placer(state, spec['elements'], h))
        bad = [o for o in off if not excepted(state, o[0], o[1], name)]
        for what, px, box in bad:
            failures.append(f'{name}: {what} ' + ('missing' if px is None else f'{px}px off') + f' (web {[round(v) for v in box]})')
        if INCOMING.match(state) and not DIALOG.match(state) and not SHEET.match(state):
            # the page under the strip, laid where the phone draws it
            sh = round((BAR if BOTTOM.match(state) else TABS_BOTTOM - TABS_TOP) * dpr)
            moved = web.copy()
            moved.paste(web.crop((0, round(TABS_BOTTOM * dpr), web.width, web.height)), (0, round(TABS_BOTTOM * dpr) - sh))
            web = moved
            for img in (web, app):
                img.paste((0, 0, 0), (0, round((h - BAR) * dpr), img.width, img.height))
        d = ImageChops.difference(web, app)
        r, g, b = d.split()
        mask = ImageChops.lighter(ImageChops.lighter(r, g), b).point(lambda v: 255 if v > THRESHOLD else 0)
        shares = []
        for region, top, bottom in (('header', 0, 95), ('tabs', 95, 158), ('body', 158, h)):
            part = mask.crop((0, round(top * dpr), mask.width, min(mask.height, round(bottom * dpr))))
            share = round(100 * part.histogram()[255] / max(1, part.width * part.height), 2)
            shares.append(share)
            most = LIMITS.get((state, region), LIMITS.get(region, 100))
            if share > most:
                failures.append(f'{name}: {region} differs in {share}% of its pixels (limit {most})')
        # colour: the mean colour of each TILE×TILE px square of the page; a
        # square whose mean differs by more than TINT (a sheet greyed, a white
        # card shaded) counts. Text a px aside moves the mean a little only.
        tiles = tinted(web, app, round(TILE * dpr))
        most = TINTS.get(state, TINT_SHARE)
        if COLOUR.match(state) and tiles > most:
            failures.append(f'{name}: colour differs in {tiles}% of its {TILE} px squares (limit {most})')
        lines.append(f'| {name} | {len(bad)} | {shares[0]} | {shares[1]} | {shares[2]} | {tiles} |')
    lines += ['', 'Allowed to differ:'] + [f'- {st} {pat}' + (f' (up to {most} px)' if most else '') + f': {why}' for st, pat, most, why in EXCEPT]
    open(os.path.join(OUT, 'report.md'), 'w', encoding='utf-8').write('\n'.join(lines) + '\n')
    open(os.path.join(OUT, 'failures.txt'), 'w', encoding='utf-8').write('\n'.join(failures) + '\n')
    print('\n'.join(lines))
    for f in failures:
        print('FAIL', f)
    return 1 if failures else 0


sys.exit(main())
