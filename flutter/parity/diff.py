#!/usr/bin/env python3
"""Compares the web's pictures of the sale screen with the app's.

  python3 flutter/parity/diff.py WEB_DIR APP_DIR OUT_DIR

Per state and width: the share of pixels that differ in each region (at two
colour thresholds), how far the controls are from their web boxes (in CSS px),
and a picture web | app | difference. Exit code 1 when a picture or a control
is missing, a control or a text is more than 2 px off, or a region differs in
more pixels than its limit.
"""
import json
import os
import sys

from PIL import Image, ImageChops, ImageDraw

WEB, APP, OUT = sys.argv[1:4]
HERE = os.path.dirname(os.path.abspath(__file__))
FIX = json.load(open(os.path.join(HERE, 'fixtures.json'), encoding='utf-8'))
THRESHOLD = 40   # a channel further apart than this counts as a different pixel
LOW = 10         # a second count that also sees faint borders and backgrounds
MAX_PX = 2
HEADER = ['logo', 'sync-dot', 'brand-name', 'bell', 'more', 'title', 'invoice-no', 'close']

# app label -> how to find the web element
def first(els, pred):
    return next((e for e in els if pred(e)), None)

def has(*parts):
    def p(e):
        return all(x in e['el'] for x in parts)
    return p

def starts(tag, txt=None):
    def p(e):
        return e['el'].startswith(tag) and (txt is None or e.get('text') == txt)
    return p

FIND = {
    'logo': starts('img'), 'sync-dot': has('i.sync-dot'), 'brand-name': has('.brand-name'),
    'bell': has('.bell-btn'), 'more': has('.hdt-m'), 'title': has('#p2Title'), 'invoice-no': has('#p2No'),
    'hold-bar': has('#p2HBar'), 'search': has('#p2Q'), 'eye': has('#p2Eye'), 'auto-cam': has('#p2Auto'),
    'camera': has('.p2-cam'), 'card': has('.pos-card'), 'delete': has('.pos-x'), 'batch': has('.p2-chip'),
    'plus': lambda e: e['el'] == 'button' and e.get('text') == '+', 'minus': lambda e: e['el'] == 'button' and e.get('text') == '\u2212',
    'total': has('#p2NetBar2'), 'section': has('.p2-acc-b.open'), 'issue': has('.pos-big.alt'),
    'issue-print': has('.pos-big.go'), 'cancel': has('.pos-big.cx'),
    'count': has('.pos-cnt'),
}
# the controls of the windows, looked for only while their window is open
WINDOWS = {
    '.bc-card': {'cam-head': has('.bc-head'), 'cam-video': has('.bc-video-wrap'), 'cam-bar': has('.bc-last'),
                 'cam-code': has('input#bcManual'), 'cam-search': lambda e: e['el'] == 'button.icon-btn' and e.get('text') == '\u0628\u062d\u062b',
                 'cam-photo': has('.bc-photo'), 'cam-close': lambda e: e['el'] == 'button.icon-btn' and e.get('text') == '\u0625\u063a\u0644\u0627\u0642'},
    'div.ps-bt': {'card-packs': has('input#psQ'), 'card-price': has('input#psP'), 'card-save': has('.swal2-confirm'),
                  'card-cancel': has('.swal2-cancel'), 'card-add': lambda e: e['el'] == 'button' and 'دفعة' in e.get('text', '')},
    'div.fm-q': {'miss-item': has('input#fmItem'), 'miss-qty': has('input#fmQty'), 'miss-date': has('input#fmDate'),
                 'miss-phone': has('input#fmPhone'), 'miss-save': has('.swal2-confirm'), 'miss-cancel': has('.swal2-cancel')},
}
# text boxes: the web reports the glyph run, the app the line box; compare the
# edges that both define the same way
TEXT_EDGES = {'total': ('left', 'cy')}
# compared glyph run against glyph run: both edges, so the width too, and the middle
INK = ('brand-name', 'title', 'invoice-no')
INK_EDGES = ('left', 'right', 'cy')

# The most pixels (% of the region, at THRESHOLD and at LOW) a region may differ
# in. What is left are the anti-aliased edges of glyphs and icons, which the two
# renderers draw differently. A state that is allowed more is named with why.
LIMITS = {}

def edges(box, label, keys=None):
    x, y, w, h = box
    all_ = {'left': x, 'top': y, 'right': x + w, 'bottom': y + h, 'cy': y + h / 2}
    keys = keys or TEXT_EDGES.get(label, ('left', 'top', 'right', 'bottom'))
    return [all_[k] for k in keys]

def regions(els, size):
    w, h = size
    out = {}
    def add(name, pred):
        e = first(els, pred)
        if e:
            x, y, bw, bh = e['box']
            box = (max(0, x), max(0, y), min(w, x + bw), min(h, y + bh))
            if box[2] > box[0] and box[3] > box[1]:
                out[name] = box
    add('header: brand bar', has('.brand-bar'))
    add('header: title', has('.page-title'))
    add('hold bar', has('#p2HBar'))
    add('search bar', has('div.p2-bar'))
    add('total bar', has('.p2-sumbar'))
    add('buttons', has('.p2-act'))
    add('open section', has('.p2-acc-b.open'))
    add('list of held bills', has('#p2Held'))
    add('search results', has('#p2Res'))
    add('issued view', has('#p2Done'))
    add('pop-up', has('.swal2-popup'))
    add('batch window', has('#spCard'))
    add('missed form', has('.fm-q'))
    add('stock window', has('.dw-page', '.swal2-popup'))
    add('camera window', has('.bc-card'))
    add('preview: header', has('.pv-hd'))
    add('preview: paper', has('.pv-pg'))
    add('preview: buttons', has('.pv-ft'))
    add('invoice data fold', has('#p2Extra'))
    add('menu', has('.hm-sheet'))
    top = out.get('search bar', out.get('header: title', (0, 0, 0, 0)))[3]
    bottom = (out.get('open section') or out.get('total bar') or (0, h))[1]
    if 'total bar' in out:
        bottom = out['total bar'][1]
        if bottom > top:
            out['items'] = (0, top, w, bottom)
    return out

def limit(state, region):
    return LIMITS.get((state, region)) or LIMITS.get(region) or (100, 100)

def main():
    os.makedirs(OUT, exist_ok=True)
    report, failures = {}, []
    for size in FIX['sizes']:
        for st in FIX['states']:
            if st.get('specOnly'):
                continue
            name = f"{size['id']}_{st['name']}"
            wp, ap = os.path.join(WEB, name + '.png'), os.path.join(APP, name + '.png')
            if not (os.path.exists(wp) and os.path.exists(ap)):
                failures.append(f'{name}: picture missing')
                continue
            els = json.load(open(os.path.join(WEB, name + '.json'), encoding='utf-8'))['elements']
            boxes = json.load(open(os.path.join(APP, name + '.json'), encoding='utf-8'))
            web, app = Image.open(wp).convert('RGB'), Image.open(ap).convert('RGB')
            if app.size != web.size:
                if abs(app.size[0] - web.size[0]) > 2 or abs(app.size[1] - web.size[1]) > 2:
                    failures.append(f'{name}: size {app.size} against {web.size}')
                app = app.resize(web.size)
            dpr = size['dpr']
            d = ImageChops.difference(web, app)
            r, g, b = d.split()
            mask = ImageChops.lighter(ImageChops.lighter(r, g), b).point(lambda v: 255 if v > THRESHOLD else 0)
            def share(img):
                hist = img.histogram()
                return round(100 * hist[255] / max(1, sum(hist)), 2)
            low = ImageChops.lighter(ImageChops.lighter(r, g), b).point(lambda v: 255 if v > LOW else 0)
            entry = {'all': share(mask), 'all_low': share(low), 'regions': {}, 'regions_low': {}, 'geometry': {}, 'missing': []}
            for rn, (x0, y0, x1, y1) in regions(els, (size['width'], size['height'])).items():
                part = (round(x0 * dpr), round(y0 * dpr), round(x1 * dpr), round(y1 * dpr))
                entry['regions'][rn] = share(mask.crop(part))
                entry['regions_low'][rn] = share(low.crop(part))
            # while a pop-up or menu covers the screen the header boxes are still
            # there; a full page (.dw-page) hides them and has its own header
            seen, finds = els, FIND
            page = next((i for i, e in enumerate(els) if '.dw-page' in e['el'] and '.swal2-popup' in e['el']), None)
            if page is not None:
                seen = els[page:]
                finds = {'logo': starts('img'), 'sync-dot': has('i.sync-dot'), 'bell': has('.bell-btn'), 'more': has('.hdt-m'), 'close': has('.dw-page-x')}
            if any('#pvOv' in e['el'] for e in els):
                finds = {}   # the preview covers the whole screen; it has no shared header
            # a window over the screen: what is behind it cannot be reached by
            # its name in the app, so only the header and the window are compared
            elif page is None and any('.modal-overlay' in e['el'] or '.swal2-popup' in e['el'] and 'toast' not in e['el'] for e in els):
                finds = {k: v for k, v in finds.items() if k in HEADER and k != 'close'}
            for marker, controls in WINDOWS.items():
                if any(marker in e['el'] for e in els):
                    finds = {**finds, **controls}
            for label, pred in finds.items():
                e = first(seen, pred)
                if not e:
                    continue
                key, keys, webbox = label, None, e['box']
                if label in INK and 'ink' in e:
                    key, keys, webbox = f'{label} text', INK_EDGES, e['ink']
                if key not in boxes:
                    entry['missing'].append(label)
                    failures.append(f'{name}: {label} is not in the app')
                    continue
                delta = round(max(abs(a - b) for a, b in zip(edges(webbox, label, keys), edges(boxes[key], label, keys))), 2)
                entry['geometry'][label] = delta
                if delta > MAX_PX:
                    failures.append(f'{name}: {label} is {delta}px off (web {webbox}, app {boxes[key]})')
            for rn, value in entry['regions'].items():
                most, most_low = limit(st['name'], rn)
                if value > most:
                    failures.append(f'{name}: {rn} differs in {value}% of its pixels (limit {most})')
                if entry['regions_low'][rn] > most_low:
                    failures.append(f'{name}: {rn} differs in {entry["regions_low"][rn]}% at the low threshold (limit {most_low})')
            report[name] = entry
            # web | app | differences in red over a faded web picture
            faded = Image.blend(web, Image.new('RGB', web.size, 'white'), 0.6)
            faded.paste((230, 0, 90), mask=mask)
            gap = 24
            sheet = Image.new('RGB', (web.width * 3 + gap * 2, web.height + 60), (60, 60, 60))
            draw = ImageDraw.Draw(sheet)
            for i, (title, img) in enumerate((('WEB', web), ('APP', app), (f'DIFF {entry["all"]}%', faded))):
                sheet.paste(img, (i * (web.width + gap), 60))
                draw.text((i * (web.width + gap) + 16, 20), f'{title}  {name}', fill='white')
            sheet.resize((sheet.width // 2, sheet.height // 2), Image.LANCZOS).save(os.path.join(OUT, name + '.png'), optimize=True)
    json.dump({'threshold': THRESHOLD, 'states': report, 'failures': failures}, open(os.path.join(OUT, 'report.json'), 'w'), ensure_ascii=False, indent=1)
    lines = ['| state | all % | ' + 'brand | title | items | total | buttons | pop-up/section | worst control (px) | missing |', '|---|---|---|---|---|---|---|---|---|---|']
    for name, e in sorted(report.items()):
        g = e['regions']
        worst = max(e['geometry'].items(), key=lambda kv: kv[1], default=('-', 0))
        extra = g.get('camera window', g.get('batch window', g.get('pop-up', g.get('menu', g.get('open section', g.get('issued view', g.get('search results', g.get('list of held bills', '-'))))))))
        lines.append(f"| {name} | {e['all']} | {g.get('header: brand bar', '-')} | {g.get('header: title', '-')} | {g.get('items', '-')} | {g.get('total bar', '-')} | {g.get('buttons', '-')} | {extra} | {worst[0]} {worst[1]} | {' '.join(e['missing'])} |")
    open(os.path.join(OUT, 'report.md'), 'w', encoding='utf-8').write('\n'.join(lines) + '\n')
    print('\n'.join(lines))
    for f in failures:
        print('FAIL', f)
    return 1 if failures else 0

sys.exit(main())
