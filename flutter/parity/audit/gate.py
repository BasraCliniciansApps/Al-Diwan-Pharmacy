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
GATED = re.compile(r'^(bill_|head_)')

# (state pattern, pattern over «kind:words», most px off (None: any, or missing), why)
EXCEPT = [
    ('.', r'^text:الفواتير$', 3, 'the page title in Aref Ruqaa: Flutter draws the word 2.5 px wider than Chrome, from the same left edge'),
    ('^bill_sync_item$', r'^text:(INV-1ABC-0001|السبب)', None, 'other data: the app lists only sales made on this phone, so the state is a fresh refused sale with its own number and reason'),
    ('^bill_sync_item$', r'^text:بدون اسم$', 3, 'other data: the invoice number before the name has other digits, so another width'),
]
# region -> most % of pixels over THRESHOLD; (state, region) wins
LIMITS = {}

HEADER = 95
PAGE = re.compile(r'^bill_(search|none|bottom|cancelled|sync_item|debt|reports|reports_bottom|reports_empty|settings_open)$')
DROPPED = {'bill_prev_empty': 'the phone has no «معاينة الفاتورة» tab: the eye opens the receipt in a pop-up'}


def clean(s):
    return re.sub(r'\s+', ' ', re.sub('[\u200e\u200f\u2066-\u2069\u202a-\u202e]', '', s)).strip()


def excepted(state, what, px):
    return next((why for st, pat, most, why in EXCEPT
                 if re.search(st, state) and re.search(pat, what) and (most is None or (px is not None and px <= most))), None)


def geometry(els, app, w, h, header_only=False):
    boxes = app['boxes']
    texts = [(clean(t), r) for t, r in app['texts']]
    off = []
    for e in els:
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
            # a child element inside (a <bdi> time) leaves a hole in the web's own text
            holes = '.*?'.join(re.escape(clean(p)) for p in re.split(r'\s{2,}', e['text']) if clean(p))
            found = [r for t, r in texts if holes and re.search(holes, t)]
            exact = [r for t, r in texts if t == words]
            if not found:
                off.append((f'text:{words[:40]}', None, e['ink']))
                continue
            # the app may draw a longer run that holds these words: then only its middle line is compared
            best = min([max(abs(ix - a), abs(ix + iw - a - c), abs(iy + ih / 2 - b - d / 2)) for a, b, c, d in exact]
                       + [abs(iy + ih / 2 - b - d / 2) for t, (a, b, c, d) in texts if t != words and holes and re.search(holes, t)])
            if best > MAX_PX:
                off.append((f'text:{words[:40]}', round(best, 1), e['ink']))
    return off


def main():
    os.makedirs(OUT, exist_ok=True)
    failures, lines = [], ['| state | controls+texts off | header % | tabs % | body % |', '|---|---|---|---|---|']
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
        off = geometry(spec['elements'], json.load(open(rp, encoding='utf-8')), w, h, header_only=bool(PAGE.match(state)))
        bad = [o for o in off if not excepted(state, o[0], o[1])]
        for what, px, box in bad:
            failures.append(f'{name}: {what} ' + ('missing' if px is None else f'{px}px off') + f' (web {[round(v) for v in box]})')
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
        lines.append(f'| {name} | {len(bad)} | {shares[0]} | {shares[1]} | {shares[2]} |')
    lines += ['', 'Allowed to differ:'] + [f'- {st} {pat}' + (f' (up to {most} px)' if most else '') + f': {why}' for st, pat, most, why in EXCEPT]
    open(os.path.join(OUT, 'report.md'), 'w', encoding='utf-8').write('\n'.join(lines) + '\n')
    open(os.path.join(OUT, 'failures.txt'), 'w', encoding='utf-8').write('\n'.join(failures) + '\n')
    print('\n'.join(lines))
    for f in failures:
        print('FAIL', f)
    return 1 if failures else 0


sys.exit(main())
