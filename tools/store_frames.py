"""Store pictures: a headline and a line about it over the app's sky, with the
screen in a rounded frame below. Run from the repo root: python tools/store_frames.py
Writes ios/appstore/framed/{ipad-13,iphone-6.9}/ and play/store/framed/{tablet,phone}/."""
import os
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FONTS = os.path.join(ROOT, 'app/src/main/res/font')

def font(name, weight, size):
    f = ImageFont.truetype(os.path.join(FONTS, name), size)
    f.set_variation_by_name(weight)
    return f

LIGHT = dict(top=(191, 212, 255), bottom=(220, 203, 255), ink=(31, 26, 46), sub=(78, 64, 112), ctop=(255, 255, 255), cmid=(211, 217, 250), clow=(179, 184, 239), cshadow=(98, 86, 200, 70))
DARK = dict(top=(29, 42, 82), bottom=(48, 36, 90), ink=(240, 234, 255), sub=(196, 180, 240), ctop=(228, 225, 247), cmid=(154, 160, 220), clow=(110, 104, 180), cshadow=(10, 6, 30, 110))

def sky(w, h, c):
    g = Image.new('RGB', (1, 256))
    for y in range(256):
        t = y / 255
        g.putpixel((0, y), tuple(int(c['top'][i] * (1 - t) + c['bottom'][i] * t) for i in range(3)))
    im = g.resize((w, h), Image.BICUBIC).convert('RGBA')
    # the app's soft 3D cartoon clouds along the top
    u = w / 100
    for cx, cy, size in ([(8, 6.5, 5), (92, 5.5, 4.2), (97, 11, 2.2)] if w > h else [(11, 6.5, 7.5), (90, 5, 6), (80, 9.5, 3)]):
        im = cloud(im, cx * u, cy * u, size * u, c)
    return im

PUFFS = [(-0.62, 0.12, 0.34), (-0.25, -0.18, 0.46), (0.2, -0.3, 0.52), (0.58, 0.02, 0.38), (0.0, 0.18, 0.42), (-0.35, 0.22, 0.3), (0.4, 0.24, 0.3)]

def cloud(im, cx, cy, size, c):
    """One cloud like the app's: overlapping puffs with a flat-ish bottom, white on top fading to
    lilac below, a soft coloured shadow under it. Drawn at 3x and scaled down for smooth edges."""
    k = 3; W, H = int(size * 2.4), int(size * 1.6)
    m = Image.new('L', (W * k, H * k), 0); d = ImageDraw.Draw(m)
    ox, oy = W * k / 2, size * k * 0.95
    for px, py, r in PUFFS:
        R = r * size * k
        d.ellipse([ox + px * size * k - R, oy + py * size * k - R, ox + px * size * k + R, oy + py * size * k + R], fill=255)
    d.rectangle([0, oy + 0.42 * size * k, W * k, H * k], fill=0)  # flat bottom
    g = Image.new('RGB', (1, 256))
    for y in range(256):
        t = y / 255
        a, b, tt = (c['ctop'], c['cmid'], t / 0.55) if t < 0.55 else (c['cmid'], c['clow'], (t - 0.55) / 0.45)
        g.putpixel((0, y), tuple(int(a[i] * (1 - tt) + b[i] * tt) for i in range(3)))
    top = int(oy - 0.85 * size * k); bot = int(oy + 0.42 * size * k)
    fill = Image.new('RGB', (W * k, H * k), c['cmid'])
    fill.paste(g.resize((W * k, max(1, bot - top))), (0, max(0, top)))
    m = m.resize((W, H), Image.BOX); fill = fill.resize((W, H), Image.BOX)
    x0, y0 = int(cx - W / 2), int(cy - size * 0.95)
    sh = Image.new('RGBA', im.size, (0, 0, 0, 0))
    shade = Image.new('RGBA', (W, H), c['cshadow'][:3] + (0,)); shade.putalpha(m.point(lambda v: v * c['cshadow'][3] // 255))
    sh.alpha_composite(shade, (max(0, x0), max(0, int(y0 + size * 0.12))), (max(0, -x0), max(0, -int(y0 + size * 0.12))))
    im = Image.alpha_composite(im, sh.filter(ImageFilter.GaussianBlur(size * 0.1)))
    piece = fill.convert('RGBA'); piece.putalpha(m)
    layer = Image.new('RGBA', im.size, (0, 0, 0, 0)); layer.alpha_composite(piece, (max(0, x0), max(0, y0)), (max(0, -x0), max(0, -y0)))
    return Image.alpha_composite(im, layer)

def wrap(text, f, width, draw):
    words, lines, line = text.split(), [], ''
    for w in words:
        t = (line + ' ' + w).strip()
        if draw.textlength(t, font=f) <= width or not line: line = t
        else: lines.append(line); line = w
    lines.append(line); return lines

def frame(shot, size, title, line, dark=False, bleed=False):
    W, H = size; c = DARK if dark else LIGHT
    im = sky(W, H, c); d = ImageDraw.Draw(im)
    portrait = H > W
    tsize = int(W * (0.08 if portrait else 0.042)); ssize = int(tsize * (0.52 if portrait else 0.48))
    tf, sf = font('bricolage.ttf', 'ExtraBold', tsize), font('figtree.ttf', 'Medium', ssize)
    maxw = W * (0.86 if portrait else 0.8)
    y = H * (0.055 if portrait else 0.05)
    for ln in wrap(title, tf, maxw, d):
        d.text((W / 2, y), ln, font=tf, fill=c['ink'], anchor='ma'); y += tsize * 1.08
    y += tsize * 0.22
    for ln in wrap(line, sf, maxw, d):
        d.text((W / 2, y), ln, font=sf, fill=c['sub'], anchor='ma'); y += ssize * 1.3
    top = int(y + H * 0.03)
    s = Image.open(shot).convert('RGB')
    room_w = W * (0.84 if portrait else 0.86)
    room_h = (H * 1.2 if bleed else H * 0.965) - top
    k = min(room_w / s.width, room_h / s.height)
    sw, sh = int(s.width * k), int(s.height * k)
    s = s.resize((sw, sh), Image.LANCZOS)
    r = int(min(sw, sh) * (0.06 if portrait else 0.03)); pad = max(6, int(W * 0.006))
    x = (W - sw) // 2
    shadow = Image.new('RGBA', (W, H), (0, 0, 0, 0)); sd = ImageDraw.Draw(shadow)
    sd.rounded_rectangle([x - pad, top - pad + W * 0.01, x + sw + pad, top + sh + pad + W * 0.01], r + pad, fill=(40, 20, 90, 90))
    im = Image.alpha_composite(im, shadow.filter(ImageFilter.GaussianBlur(W * 0.018)))
    d = ImageDraw.Draw(im)
    rim = (255, 255, 255) if not dark else (70, 60, 110)
    d.rounded_rectangle([x - pad, top - pad, x + sw + pad, top + sh + pad], r + pad, fill=rim)
    # many small, subtle cloud bumps along the frame's top edge, like the app's cards and toolbars
    br = W * 0.012; n = int((sw - 2 * r) / (br * 1.5))
    for i in range(n + 1):
        bx = x + r + i * (sw - 2 * r) / max(1, n); rr = br * (0.8 + 0.35 * ((i * 7) % 5) / 4)
        d.ellipse([bx - rr, top - pad - rr * 0.55, bx + rr, top - pad + rr * 1.45], fill=rim)
    mask = Image.new('L', (sw, sh), 0); ImageDraw.Draw(mask).rounded_rectangle([0, 0, sw - 1, sh - 1], r, fill=255)
    im.paste(s, (x, top), mask)
    return im.convert('RGB')

IOS = [
    ('1-library', 'All your notes, organised', 'Folders, coloured covers and papers for every subject'),
    ('2-statics', 'Write naturally with Apple Pencil', 'Smooth, low-latency ink that feels like paper'),
    ('3-shapes', 'Hold to snap perfect shapes', 'Lines, circles, arrows and shapes for your subject'),
    ('4-pens', 'Pens just the way you like them', 'Fountain pen, ballpoint, highlighter and your own colours'),
    ('5-circuits', 'Diagrams for every subject', 'Engineering, circuits, graphs, biology and more'),
    ('6-economics', 'Graphs in seconds', 'Shapes line up with each other as you move them'),
    ('7-pdf', 'Write right on your lecture slides', 'Open PDFs and PowerPoint, then add your notes'),
    ('8-backups', 'Your notes, always safe', 'Backs up by itself to iCloud, Google Drive or a file'),
    ('9-settings', 'Make it yours', 'Five colour themes, light and dark, in six languages'),
    ('10-dark-library', 'Easy on the eyes at night', 'A dark mode made for late study sessions'),
    ('8-dark-library', 'Easy on the eyes at night', 'A dark mode made for late study sessions'),
]
PLAY_TAB = [
    ('1-notes', 'Write naturally with your S Pen', 'Smooth, low-latency ink that feels like paper'),
    ('2-library', 'All your notes, organised', 'Folders, coloured covers and papers for every subject'),
    ('3-pdf', 'Write right on your lecture slides', 'Open PDFs and PowerPoint, then add your notes'),
    ('4-shapes', 'Hold to snap perfect shapes', 'Lines, circles, arrows and shapes for your subject'),
    ('5-subjects', 'Diagrams for every subject', 'Engineering, circuits, graphs, biology and more'),
    ('6-dark', 'Easy on the eyes at night', 'A dark mode made for late study sessions'),
]
PLAY_PHONE = [
    ('1-library', 'All your notes, organised', 'Folders, coloured covers and papers for every subject'),
    ('2-notes', 'Your notes, on your phone too', 'Read and write anywhere, backed up to Google Drive'),
]

def run(src, out, specs, size, bleed):
    os.makedirs(out, exist_ok=True)
    for name, title, line in specs:
        p = os.path.join(src, name + '.png')
        if not os.path.exists(p): continue
        frame(p, size, title, line, dark='dark' in name, bleed=bleed).save(os.path.join(out, name + '.png'))
        print(out, name)

if __name__ == '__main__':
    j = lambda *a: os.path.join(ROOT, *a)
    run(j('ios/appstore/screenshots/ipad-13'), j('ios/appstore/framed/ipad-13'), IOS, (2752, 2064), False)
    run(j('ios/appstore/screenshots/iphone-6.9'), j('ios/appstore/framed/iphone-6.9'), IOS, (1320, 2868), True)
    run(j('play/store/tablet'), j('play/store/framed/tablet'), PLAY_TAB, (2560, 1440), False)
    run(j('play/store/phone'), j('play/store/framed/phone'), PLAY_PHONE, (1080, 1920), True)
