#!/usr/bin/env python3
"""Puts each audit state's web and app pictures side by side with the pixels
that differ, and prints the numbers. It never fails: this is a report."""
import json, os, sys
from PIL import Image, ImageChops, ImageDraw

web, app, out = sys.argv[1:4]
os.makedirs(out, exist_ok=True)
rows = []
for f in sorted(os.listdir(web)):
    if not f.endswith('.png'):
        continue
    name = f[:-4]
    a = Image.open(os.path.join(web, f)).convert('RGB')
    path = os.path.join(app, f)
    if not os.path.exists(path):
        rows.append((name, None, None))
        continue
    b = Image.open(path).convert('RGB')
    if b.size != a.size:
        b = b.resize(a.size)
    d = ImageChops.difference(a, b).convert('L')
    mask = d.point(lambda v: 255 if v > 40 else 0)
    def share(box):
        c = mask.crop(box)
        return round(100 * c.histogram()[255] / (c.width * c.height), 1)
    top = int(a.height * 0.12)
    rows.append((name, share((0, 0, a.width, a.height)), share((0, 0, a.width, top))))
    red = Image.new('RGB', a.size, (230, 0, 90))
    faded = Image.blend(a, Image.new('RGB', a.size, 'white'), 0.65)
    faded.paste(red, (0, 0), mask)
    sheet = Image.new('RGB', (a.width * 3 + 24, a.height + 40), (60, 60, 60))
    draw = ImageDraw.Draw(sheet)
    for i, (im, t) in enumerate(((a, 'WEB'), (b, 'APP'), (faded, 'DIFF'))):
        sheet.paste(im, (i * (a.width + 12), 40))
        draw.text((i * (a.width + 12) + 8, 12), f'{t} {name}', fill='white')
    sheet.resize((sheet.width // 2, sheet.height // 2)).save(os.path.join(out, name + '.png'))
with open(os.path.join(out, 'report.md'), 'w') as r:
    r.write('| state | % of pixels that differ | top 12% (header) |\n|---|---|---|\n')
    for name, all_, head in rows:
        r.write(f'| {name} | {all_ if all_ is not None else "no app picture"} | {head if head is not None else "-"} |\n')
print(open(os.path.join(out, 'report.md')).read())
for p in (web, app):
    q = os.path.join(p, 'problems.txt')
    if os.path.exists(q):
        print(p, 'problems:\n' + open(q).read())
