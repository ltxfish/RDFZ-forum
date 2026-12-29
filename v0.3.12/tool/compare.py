#!/usr/bin/env python3
"""Side-by-side previews: rebuild goldens vs. reference frames.

Usage (after the integrator ran golden_harness_test.dart):
  python3 compare.py [--goldens <project>/test/goldens/rebuild] [--out DIR]

Default out: ~/workspace/your_files/RDFZ-Forum-0.3.1-preview/
0.3.1: labels sit ABOVE each panel (never over the header row); original-app
home captioned as greyscale recording; wrong search reference dropped;
splash pairs use splash-measure full-res frames.
Writes one PNG per pair (golden | ref, labelled) plus splash_strip.png
(two rows: original app frames on top, rebuild splash goldens below) and
index.png (all pairs, small). Missing goldens/refs are skipped and listed.
Pure PIL, no flutter.
"""
import argparse
import os
import sys

from PIL import Image, ImageDraw, ImageFont

HOME = os.path.expanduser('~')
REF = f'{HOME}/workspace/rdfz-twitter-rebuild/ref'

# golden name -> (reference frame, label). Frame picks were made from
# parts/golden-harness/tmp/*_index.png (v3full = Ramirez's original app
# cold start, 24 fps from ~t=4.6 s; v2full = X scroll video; v3home = original
# home screenshot).
PAIRS = [
    ('01_home', f'{REF}/v3home/home.png', '首页 vs 原版首页（原版配图为录屏灰度，非目标色）'),
    ('01_home', f'{REF}/v2full/f001.png', '首页 vs X 首页'),
    ('02_scroll_half', f'{REF}/v2full/f005.png', '下滑一半 vs X（顶栏收起中）'),
    ('03_scroll_hidden', f'{REF}/v2full/f010.png', '下滑到底 vs X（顶栏全收）'),
    ('04_scroll_reverse_half', f'{REF}/v2full/f015.png', '回拉 vs X（顶栏回来）'),
    ('05_scroll_released', f'{REF}/v2full/f014.png', '松手 vs X'),
]
# rebuild splash golden (ms) -> original frame in v3full
# (parts/upgrade-notes/SPLASH_COMPARE_SPEC.md, checked vs orig_pts.txt)
SPLASH_DIR = f'{HOME}/workspace/rdfz-twitter-rebuild/parts/splash-measure/frames/orig'
SPLASH = [(59, 'f_0018'), (141, 'f_0020'), (182, 'f_0021'), (223, 'f_0022'),
          (265, 'f_0023'), (306, 'f_0024'), (347, 'f_0025'), (430, 'f_0027')]
EXTRA = ['02b_scroll_24dp_180ms', '06_search', '07_profile', '08_bookmarks', '09_groups',
         '10_compose', '10b_speed_dial', '11_detail', '13_group_editor']

H = 1200  # each panel is scaled to this height


def font(sz):
    for f in ['/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc',
              '/usr/share/fonts/opentype/noto/NotoSerifCJK-Bold.ttc',
              f'{HOME}/workspace/rdfz-forum-recovery/tools/NotoSansSC-Regular.otf']:
        if os.path.exists(f):
            try:
                return ImageFont.truetype(f, sz)
            except OSError:
                pass
    return ImageFont.load_default()


def panel(path, h=H):
    im = Image.open(path).convert('RGB')
    return im.resize((round(im.width * h / im.height), h), Image.LANCZOS)


def label(im, text, f, color=(200, 30, 30)):
    # Caption band ABOVE the image: nothing of the screenshot is covered.
    band = Image.new('RGB', (im.width, 52), color)
    ImageDraw.Draw(band).text((10, 6), text, fill='white', font=f)
    out = Image.new('RGB', (im.width, im.height + 52))
    out.paste(band, (0, 0))
    out.paste(im, (0, 52))
    return out


def hcat(ims, gap=16, bg=(60, 60, 60)):
    w = sum(i.width for i in ims) + gap * (len(ims) - 1)
    h = max(i.height for i in ims)
    out = Image.new('RGB', (w, h), bg)
    x = 0
    for i in ims:
        out.paste(i, (x, 0))
        x += i.width + gap
    return out


def vcat(ims, gap=16, bg=(60, 60, 60)):
    w = max(i.width for i in ims)
    h = sum(i.height for i in ims) + gap * (len(ims) - 1)
    out = Image.new('RGB', (w, h), bg)
    y = 0
    for i in ims:
        out.paste(i, (0, y))
        y += i.height + gap
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--goldens', default=f'{HOME}/workspace/rdfz-twitter-rebuild/app/test/goldens/rebuild')
    ap.add_argument('--out', default=f'{HOME}/workspace/your_files/RDFZ-Forum-0.3.1-preview')
    a = ap.parse_args()
    if not os.path.isdir(a.goldens):
        sys.exit(f'goldens dir not found: {a.goldens}  (pass --goldens)')
    os.makedirs(a.out, exist_ok=True)
    f = font(34)
    made, missing, thumbs = [], [], []

    for i, (g, ref, text) in enumerate(PAIRS):
        gp = os.path.join(a.goldens, g + '.png')
        if not (os.path.exists(gp) and os.path.exists(ref)):
            missing.append(f'{g} / {os.path.relpath(ref, REF)}')
            continue
        im = hcat([label(panel(gp), '重做 0.3.1', f), label(panel(ref), '参考', f)])
        im = label(im, text, f, (30, 30, 30))
        name = f'cmp_{i:02d}_{g}.png'
        im.save(os.path.join(a.out, name))
        made.append(name)
        thumbs.append(im)

    for g in EXTRA:
        gp = os.path.join(a.goldens, g + '.png')
        if os.path.exists(gp):
            im = label(panel(gp), f'重做 0.3.1 · {g}', f)
            im.save(os.path.join(a.out, f'{g}.png'))
            made.append(f'{g}.png')
            thumbs.append(im)
        else:
            missing.append(g)

    top, bot = [], []
    for ms, fr in SPLASH:
        gp = os.path.join(a.goldens, f'splash_{ms:03d}.png')
        rp = None
        for ext in ('png', 'jpg'):
            if os.path.exists(f'{SPLASH_DIR}/{fr}.{ext}'):
                rp = f'{SPLASH_DIR}/{fr}.{ext}'
        rp = rp or f'{SPLASH_DIR}/{fr}.png'
        if os.path.exists(gp) and os.path.exists(rp):
            top.append(label(panel(rp, 800), f'原版 {fr}', font(28)))
            bot.append(label(panel(gp, 800), f'重做 {ms}ms', font(28)))
        else:
            missing.append(f'splash {ms}ms / {fr}')
    if top:
        strip = vcat([hcat(top, 8), hcat(bot, 8)], 8)
        strip.save(os.path.join(a.out, 'splash_strip.png'))
        made.append('splash_strip.png')

    if thumbs:
        small = [t.resize((round(t.width * 500 / t.height), 500)) for t in thumbs]
        rows = [hcat(small[i:i + 4], 12) for i in range(0, len(small), 4)]
        vcat(rows, 12).save(os.path.join(a.out, 'index.png'))
        made.append('index.png')

    print('made:', *made, sep='\n  ')
    if missing:
        print('missing (skipped):', *missing, sep='\n  ')


if __name__ == '__main__':
    main()
