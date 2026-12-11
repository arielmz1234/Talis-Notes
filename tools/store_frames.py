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

ACCENT = (122, 78, 214)

def header(size, title, line, dark):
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
    return im, int(y + H * 0.03)

def panel(im, box, r, dark, bumps=True):
    """A white card with a soft shadow and the app's small cloud bumps along its top edge."""
    W, H = im.size; x0, y0, x1, y1 = box
    shadow = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    ImageDraw.Draw(shadow).rounded_rectangle([x0, y0 + W * 0.01, x1, y1 + W * 0.01], r, fill=(40, 20, 90, 90))
    im = Image.alpha_composite(im, shadow.filter(ImageFilter.GaussianBlur(W * 0.018)))
    d = ImageDraw.Draw(im); rim = (255, 255, 255) if not dark else (70, 60, 110)
    d.rounded_rectangle(box, r, fill=rim)
    if bumps:
        br = W * 0.012; span = (x1 - x0) - 2 * r; n = int(span / (br * 1.5))
        for i in range(n + 1):
            bx = x0 + r + i * span / max(1, n); rr = br * (0.8 + 0.35 * ((i * 7) % 5) / 4)
            d.ellipse([bx - rr, y0 - rr * 0.55, bx + rr, y0 + rr * 1.45], fill=rim)
    return im

def screen(im, shot, x, top, sw, sh, r):
    s = Image.open(shot).convert('RGB').resize((sw, sh), Image.LANCZOS)
    mask = Image.new('L', (sw, sh), 0); ImageDraw.Draw(mask).rounded_rectangle([0, 0, sw - 1, sh - 1], r, fill=255)
    im.paste(s, (x, top), mask)

def fit(shot, room_w, room_h):
    s = Image.open(shot); k = min(room_w / s.width, room_h / s.height)
    return int(s.width * k), int(s.height * k)

def frame(shot, size, title, line, dark=False, bleed=False):
    W, H = size; im, top = header(size, title, line, dark); portrait = H > W
    sw, sh = fit(shot, W * (0.84 if portrait else 0.86), (H * 1.2 if bleed else H * 0.965) - top)
    r = int(min(sw, sh) * (0.06 if portrait else 0.03)); pad = max(6, int(W * 0.006)); x = (W - sw) // 2
    im = panel(im, [x - pad, top - pad, x + sw + pad, top + sh + pad], r + pad, dark)
    screen(im, shot, x, top, sw, sh, r)
    return im.convert('RGB')

def pair(big, small, size, title, line):
    """A tablet screen with a phone screen overlapping its lower right corner."""
    W, H = size; im, top = header(size, title, line, False); portrait = H > W
    pad = max(6, int(W * 0.006))
    if portrait:
        bw, bh = fit(big, W * 0.9, H * 0.5); sw, sh = fit(small, W * 0.4, H - top - bh * 0.35)
        bx, by = int(W * 0.04), top + int(H * 0.01)
        sx, sy = W - sw - int(W * 0.06), by + int(bh * 0.55)
    else:
        bw, bh = fit(big, W * 0.7, H * 0.96 - top); sw, sh = fit(small, W * 0.24, H * 0.96 - top - H * 0.06)
        bx, by = int(W * 0.08), top
        sx, sy = W - sw - int(W * 0.1), top + int(H * 0.06)
    rb = int(min(bw, bh) * 0.03); rs = int(sw * 0.12)
    im = panel(im, [bx - pad, by - pad, bx + bw + pad, by + bh + pad], rb + pad, False)
    screen(im, big, bx, by, bw, bh, rb)
    im = panel(im, [sx - pad * 2, sy - pad * 2, sx + sw + pad * 2, sy + sh + pad * 2], rs + pad * 2, False, bumps=False)
    screen(im, small, sx, sy, sw, sh, rs)
    return im.convert('RGB')

def tick(d, cx, cy, r, col=ACCENT):
    d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=col)
    w = max(3, int(r * 0.22))
    d.line([(cx - r * 0.45, cy + r * 0.02), (cx - r * 0.1, cy + r * 0.38), (cx + r * 0.5, cy - r * 0.35)], fill=(255, 255, 255), width=w, joint='curve')

def card(size, title, line, rows=None, chips=None, foot=None):
    """A designed picture with no screen: a cloud-edged card holding ticked rows or subject chips."""
    W, H = size; im, top = header(size, title, line, False); portrait = H > W
    cw = W * (0.9 if portrait else 0.7); x0 = (W - cw) / 2
    u = W * 0.066 if portrait else min(W * 0.036, H * 0.047)
    bf, df = font('bricolage.ttf', 'Bold', int(u)), font('figtree.ttf', 'Medium', int(u * 0.68))
    cf = font('figtree.ttf', 'SemiBold', int(u * 0.72))
    probe = ImageDraw.Draw(im); items = []
    inner = cw - u * 2
    if rows:
        for head, detail in rows:
            dl = wrap(detail, df, inner - u * 1.9, probe) if detail else []
            hl = wrap(head, bf, inner - u * 1.9, probe)
            items.append((hl, dl, len(hl) * u * 1.2 + u * 0.05 + len(dl) * u * 0.9 + u * 0.75))
        ch = sum(h for _, _, h in items) + u * 1.2
    else:
        lines, cur, wsum = [], [], 0
        for t in chips:
            w = probe.textlength(t, font=cf) + u * 1.2
            if cur and wsum + w > inner: lines.append(cur); cur, wsum = [], 0
            cur.append((t, w)); wsum += w + u * 0.35
        lines.append(cur); ch = len(lines) * u * 1.55 + u * 1.6
    fh = u * 1.4 if foot else 0
    y0 = top + max(H * 0.03, (H * 0.94 - top - ch - fh) / (2.0 if portrait else 2.4))
    im = panel(im, [x0, y0, x0 + cw, y0 + ch], u * 0.9, False)
    d = ImageDraw.Draw(im)
    if rows:
        y = y0 + u * 0.9
        for head, dl, h in items:
            tick(d, x0 + u * 1.45, y + u * 0.6, u * 0.55)
            yy = y
            for hln in head: d.text((x0 + u * 2.4, yy), hln, font=bf, fill=LIGHT['ink']); yy += u * 1.2
            yy += u * 0.05
            for ln in dl: d.text((x0 + u * 2.4, yy), ln, font=df, fill=LIGHT['sub']); yy += u * 0.9
            y += h
    else:
        y = y0 + u * 0.8
        for ln in lines:
            total = sum(w for _, w in ln) + u * 0.35 * (len(ln) - 1); x = x0 + (cw - total) / 2
            for t, w in ln:
                d.rounded_rectangle([x, y, x + w, y + u * 1.2], u * 0.6, fill=(237, 230, 255))
                d.text((x + w / 2, y + u * 0.6), t, font=cf, fill=ACCENT, anchor='mm'); x += w + u * 0.35
            y += u * 1.55
    if foot:
        ff = font('figtree.ttf', 'SemiBold', int(u * 0.72)); fy = y0 + ch + u * 0.9
        for ln in wrap(foot, ff, cw, d): d.text((W / 2, fy), ln, font=ff, fill=LIGHT['sub'], anchor='ma'); fy += u * 0.95
    return im.convert('RGB')

SUBJECTS = ['Civil engineering', 'Mechanical', 'Electrical', 'Computer science', 'Nursing & health',
            'Law', 'Economics', 'Business', 'Psychology', 'Social sciences', 'Design & art']
FREE = ('Free, and it stays free', 'Every feature is free. No subscriptions, no ads, ever.',
        [('Every feature, free', 'Pens, shapes, PDFs, voice memos, backups'), ('No ads', 'Nothing between you and your notes'),
         ('No account needed', 'Open the app and start writing'), ('Nothing tracked or sold', 'Your notes stay yours')])
STUDENTS = ('Made by students, for students', 'Built around real lectures, problem sheets and exams',
            None, SUBJECTS, 'Shapes and papers for every subject')
BACKUP_IOS = ('Your notes, always safe', 'Backs up by itself whenever you leave a notebook',
              [('iCloud', 'Private to your Apple Account, on all your devices'), ('Google Drive', 'One file per notebook, in your own Drive'),
               ('A backup file', 'Save it anywhere: Files, a computer, a USB stick')], None, 'Restore everything on a new device in one tap')
BACKUP_ANDROID = ('Your notes, always safe', 'Backs up by itself whenever you leave a notebook',
                  [('Google Drive', 'One file per notebook, in your own Drive'), ('Back up by itself to a file', 'Drive, OneDrive, Dropbox or the tablet itself'),
                   ('A backup file', 'Save it anywhere, restore it anytime')], None, 'Restore everything on a new device in one tap')

SHOT = {  # headline and line for each screenshot
    'library': ('All your notes, organised', 'Folders, coloured covers and papers for every subject'),
    'pencil': ('Write naturally with Apple Pencil', 'Smooth, low-latency ink that feels like paper'),
    'spen': ('Write naturally with your S Pen', 'Smooth, low-latency ink that feels like paper'),
    'pdf': ('Write right on your lecture slides', 'Open PDFs and PowerPoint, then add your notes'),
    'diagrams': ('Diagrams for every subject', 'Engineering, circuits, graphs, biology and more'),
    'dark': ('Easy on the eyes at night', 'A dark mode made for late study sessions'),
    'shapes': ('Hold to snap perfect shapes', 'Lines, circles, arrows and shapes for your subject'),
}

def build(out, size, plan, bleed):
    os.makedirs(out, exist_ok=True)
    for f in os.listdir(out): os.remove(os.path.join(out, f))
    for i, (name, kind, arg) in enumerate(plan, 1):
        if kind == 'shot':
            t, l = SHOT[arg[1]]; im = frame(arg[0], size, t, l, dark=arg[1] == 'dark', bleed=bleed)
        elif kind == 'pair':
            im = pair(arg[0], arg[1], size, arg[2], 'Changes arrive within seconds, through your own iCloud or Google Drive' if 'iPad' in arg[2] else 'Changes arrive within seconds, through your own Google Drive')
        else:
            t, l, rows, chips, foot = arg if len(arg) == 5 else arg + (None, None)
            im = card(size, t, l, rows=rows, chips=chips, foot=foot)
        im.save(os.path.join(out, f'{i}-{name}.png')); print(out, i, name)

if __name__ == '__main__':
    j = lambda *a: os.path.join(ROOT, *a)
    ipad = lambda n: j('ios/appstore/screenshots/ipad-13', n + '.png')
    iph = lambda n: j('ios/appstore/screenshots/iphone-6.9', n + '.png')
    tab = lambda n: j('play/store/tablet', n + '.png')
    ph = lambda n: j('play/store/phone', n + '.png')
    FREE5, BI, BA, ST = FREE + (None, None), BACKUP_IOS, BACKUP_ANDROID, STUDENTS
    build(j('ios/appstore/framed/ipad-13'), (2752, 2064), [
        ('library', 'shot', (ipad('1-library'), 'library')), ('writing', 'shot', (ipad('2-statics'), 'pencil')),
        ('pdf', 'shot', (ipad('7-pdf'), 'pdf')), ('sync', 'pair', (ipad('1-library'), iph('1-library'), 'Your iPad and iPhone, in sync')),
        ('backup', 'card', BI), ('free', 'card', FREE5), ('students', 'card', ST),
        ('diagrams', 'shot', (ipad('5-circuits'), 'diagrams')), ('dark', 'shot', (ipad('10-dark-library'), 'dark')),
        ('shapes', 'shot', (ipad('3-shapes'), 'shapes'))], False)
    build(j('ios/appstore/framed/iphone-6.9'), (1320, 2868), [
        ('library', 'shot', (iph('1-library'), 'library')), ('writing', 'shot', (iph('2-statics'), 'pencil')),
        ('pdf', 'shot', (iph('7-pdf'), 'pdf')), ('sync', 'pair', (ipad('1-library'), iph('1-library'), 'Your iPad and iPhone, in sync')),
        ('backup', 'card', BI), ('free', 'card', FREE5), ('students', 'card', ST),
        ('diagrams', 'shot', (iph('5-circuits'), 'diagrams')), ('dark', 'shot', (iph('8-dark-library'), 'dark')),
        ('shapes', 'shot', (iph('3-shapes'), 'shapes'))], True)
    build(j('play/store/framed/tablet'), (2560, 1440), [
        ('writing', 'shot', (tab('1-notes'), 'spen')), ('library', 'shot', (tab('2-library'), 'library')),
        ('pdf', 'shot', (tab('3-pdf'), 'pdf')), ('sync', 'pair', (tab('2-library'), ph('1-library'), 'Your tablet and phone, in sync')),
        ('backup', 'card', BA), ('free', 'card', FREE5), ('students', 'card', ST),
        ('shapes', 'shot', (tab('4-shapes'), 'shapes'))], False)
    build(j('play/store/framed/phone'), (1080, 1920), [
        ('library', 'shot', (ph('1-library'), 'library')), ('writing', 'shot', (ph('2-notes'), 'spen')),
        ('sync', 'pair', (tab('2-library'), ph('1-library'), 'Your tablet and phone, in sync')),
        ('backup', 'card', BA), ('free', 'card', FREE5), ('students', 'card', ST)], True)
