"""Random functions, written by hand (or printed) and photographed, with every symbol's box, baseline and size."""
import functools, math, os, pickle, random, sys, time
import numpy as np, cv2
from PIL import Image, ImageDraw, ImageFont

W, H = 640, 160
WORDS = ['sin', 'cos', 'tan', 'cot', 'sec', 'csc', 'ln', 'log', 'arc', 'exp']
CLASSES = list('0123456789xyeπfgh()+−×·÷/=√|!%°,.<>≤≥') + ['frac'] + WORDS
CID = {c: i for i, c in enumerate(CLASSES)}
R = random

# height and how far the foot is above (-: below) the line, in digit heights
SIZE = {**{d: (1, 0) for d in '0123456789'}, 'x': (.68, 0), 'y': (.95, -.3), 'e': (.66, 0), 'π': (.66, 0), 'f': (1.2, -.2),
        'g': (.95, -.3), 'h': (1, 0), '+': (.6, .16), '×': (.48, .2), '·': (.08, .4), '÷': (.55, .18), '/': (1.15, -.08),
        '|': (1.3, -.18), '!': (1, 0), '%': (1, 0), '°': (.28, .72), '<': (.55, .16), '>': (.55, .16), '≤': (.7, .06),
        '≥': (.7, .06), '.': (.06, 0), ',': (.22, -.14), 's': (.66, 0), 'i': (.95, 0), 'n': (.66, 0), 'c': (.66, 0),
        'o': (.66, 0), 't': (.95, 0), 'a': (.66, 0), 'l': (1, 0), 'r': (.66, 0), 'p': (.95, -.3)}


def u(a, b): return R.uniform(a, b)


# ---------- what is written ----------
def num(big=False):
    r = R.random()
    if r < .7: return [str(R.randint(1, 9))]
    if r < .88: return [*str(R.randint(10, 99))]
    if r < .94 or not big: return [str(R.randint(0, 9)), '.', *str(R.randint(1, 9 if R.random() < .7 else 99))]
    return [*str(R.randint(100, 9999))]


def wrap(r): return ['(', *r, ')']


def power():
    r = R.random()
    if r < .55: return [R.choice('22233345')]
    if r < .63: return num()
    if r < .72: return ['−', *num()]
    if r < .82: return R.choice([[*num(), 'x'], ['−', 'x'], ['x'], ['x', R.choice('+−'), *num()]])
    if r < .87: return ['−', 'x', ('pow', ['2'])]
    if r < .93: return [*num(), '/', *num()]
    return [('frac', num(), num())]


def atom(d):
    r = R.random()
    if r < .36: return ['x']
    if r < .55: return ['x', ('pow', power())]
    if r < .62: return num(True)
    if r < .66: return [R.choice('eπ')]
    if r < .72: return ['e', ('pow', power() if R.random() < .6 else R.choice([['x'], ['−', 'x'], ['2', 'x']]))]
    if d <= 0: return ['x']
    if r < .84:
        w = R.choice(['sin', 'cos', 'tan', 'ln', 'log', 'sin', 'cos', 'tan', 'ln', 'cot', 'sec', 'csc'])
        out = [w]
        if w == 'log' and R.random() < .5: out.append(('sub', R.choice([['2'], ['3'], ['1', '0'], ['5'], ['e']])))
        elif w in ('sin', 'cos', 'tan') and R.random() < .18: out.append(('pow', R.choice([['2'], ['3'], ['−', '1'], ['2']])))
        elif w in ('sin', 'cos', 'tan') and R.random() < .12: out = ['arc', w]
        arg = R.choice([['x'], ['x'], [*num(), 'x'], expr(d - 1, 2), ['x', ('pow', ['2'])], [('frac', ['x'], num())], ['π', 'x']])
        return out + (wrap(arg) if R.random() < .75 or len(arg) > 2 else arg)
    if r < .9: return [('root', expr(d - 1, 3) if R.random() < .6 else ['x'], [R.choice('3345')] if R.random() < .18 else None)]
    if r < .93: return [('abs', expr(d - 1, 2))]
    if r < .94: return ['exp', *wrap(R.choice([['x'], ['−', 'x']]))]
    out = wrap(expr(d - 1, 2, 2))
    if R.random() < .5: out.append(('pow', power()))
    return out


def term(d):
    r = R.random()
    if d > 0 and r < .2:
        return [('frac', expr(d - 1, 2) if R.random() < .75 else num(), expr(d - 1, 2) if R.random() < .8 else num())]
    a = atom(d)
    if r < .55 and not (isinstance(a[0], str) and a[0] in '0123456789'): a = num() + a
    if d > 0 and R.random() < .1:
        a = a + (['·'] if R.random() < .35 else ['×'] if R.random() < .25 else []) + (['x'] if R.random() < .4 else wrap(expr(0, 2, 2)))
    if R.random() < .03: a = a + [R.choice('!°%')]
    if R.random() < .04: a = a + [R.choice('/÷'), *num()]
    return a


def expr(d, most, least=1):
    out = ['−'] if R.random() < .12 else []
    for i in range(R.randint(least, most)):
        if i: out.append(R.choice('++−−'))
        out += term(d)
    return out


def whole():
    if R.random() < .04:  # anything at all, so no symbol is only known in its usual place
        return [R.choice([c for c in CLASSES[:37] if c != '√']) for _ in range(R.randint(2, 8))]
    body = expr(R.choice([0, 1, 1, 2]), R.choice([1, 2, 2, 3, 4]))
    r = R.random()
    if r < .2: body = ['y', '='] + body
    elif r < .4: body = [R.choice('fffgh'), '(', 'x', ')', '='] + body
    if R.random() < .05: body += [',', 'x', R.choice('<>≤≥'), *num()]
    return body


def count(row): return sum(1 if isinstance(n, str) else 1 + sum(count(r) for r in n[1:] if r) for n in row)


# ---------- hands ----------
class Bank:
    def __init__(s, split):
        d = os.path.dirname(os.path.abspath(__file__))
        s.pts = np.load(d + '/bank_pts.npy', mmap_mode='r')
        s.ends = np.load(d + '/bank_ends.npy', mmap_mode='r')
        s.gl = np.load(d + '/bank_glyphs.npy', mmap_mode='r')
        ix = pickle.load(open(d + '/bank_index.pkl', 'rb'))
        s.ix = {k[len(split):]: v for k, v in ix.items() if k.startswith(split)}
        if split == 'test':  # the rare ones have too few other writers
            for k, v in ix.items():
                a, b = s.ix.get(k[5:], (0, 0))
                if k.startswith('train') and b - a < 25: s.ix[k[5:]] = v

    def get(s, c):
        a, b = s.ix[c]
        g = s.gl[R.randrange(a, b)]
        out = []
        for i in range(int(g[0]), int(g[1])):
            st = int(s.ends[i - 1]) if i else 0
            out.append(np.array(s.pts[st:int(s.ends[i])]))
        return out, float(g[2]), float(g[3])


def bez(*p, n=14):
    t = np.linspace(0, 1, n)[:, None]
    p = [np.array(q, np.float32) for q in p]
    if len(p) == 3: return ((1 - t) ** 2 * p[0] + 2 * t * (1 - t) * p[1] + t * t * p[2]).astype(np.float32)
    return ((1 - t) ** 3 * p[0] + 3 * t * (1 - t) ** 2 * p[1] + 3 * t * t * (1 - t) * p[2] + t ** 3 * p[3]).astype(np.float32)


def hline(x0, x1, y, j):
    n = max(2, int((x1 - x0) / .15))
    t = np.linspace(0, 1, n)
    return np.stack([x0 + (x1 - x0) * t, y + j * u(-1, 1) * t + j * u(-.6, .6) * np.sin(t * math.pi)], 1).astype(np.float32)


def vline(y0, y1, x, j): return hline(y0, y1, x, j)[:, ::-1]


class Hand:
    """One writer: their own few ways to write each symbol. Lengths in digit heights, y down, the line at 0."""
    DRAW = {'(': 1, ')': 1, '+': .75, '−': 1, '=': 1, '.': 1, '·': .6, ',': 1, '!': 1, 'x': .42, '1': .3, '7': .2, '/': .4,
            '|': .5, '<': .6, '>': .6}

    def __init__(s, bank):
        s.b = bank
        s.own = {}
        s.slant = R.gauss(.08, .16)
        s.jit = u(.02, .13)
        s.gap = u(.02, .24)
        s.low = u(.85, 1.2)
        s.wand = u(0, .06)
        s.eqgap = u(.16, .32)
        s.loose = u(.7, 1.3)

    def glyph(s, c):
        o = s.own.setdefault(c, [])
        if len(o) < 2 and (not o or R.random() < .4): o.append(s.b.get(c))
        st, w, h = R.choice(o)
        M = np.array([[1 + R.gauss(0, .05), R.gauss(0, .05)], [R.gauss(0, .05), 1 + R.gauss(0, .05)]], np.float32)
        st = [(a - [w / 2, h / 2]) @ M for a in st]
        al = np.concatenate(st)
        lo, hi = al.min(0), al.max(0)
        return [a - lo for a in st], float(hi[0] - lo[0]), float(hi[1] - lo[1])

    def drawn(s, c):
        """Symbols with too few pictures, drawn by rule; (lines, width), the line at y 0."""
        k = 1 + R.gauss(0, s.jit)
        if c in '()':
            h, b, w = 1.3 * k, u(.08, .3), u(.14, .34) * s.loose
            a = bez((w, -h + b), (-w * u(.3, .6), -h * .6 + b), (-w * u(.3, .6), -h * .3 + b), (w * u(.8, 1.1), b))
            if c == ')': a[:, 0] = w - a[:, 0]
            return [a], w
        if c == '+':
            w, y, h = u(.45, .7) * k, -u(.32, .5), u(.4, .7) * k
            return [hline(0, w, y, .05), vline(-h / 2, h / 2, 0, .04) + [w * u(.42, .58), y]], w
        if c == '−':
            w = u(.32, .75) * k
            return [hline(0, w, -u(.3, .5), .06)], w
        if c == '=':
            w, y, g = u(.42, .85) * k, -u(.3, .42), s.eqgap * u(.8, 1.2)
            return [hline(0, w * u(.9, 1.05), y - g / 2, .05), hline(u(-.05, .05), w, y + g / 2, .05)], w
        if c in '.·':
            r = u(.015, .06)
            y = -r if c == '.' else -u(.32, .48)
            t = np.linspace(0, 5, 8)
            return [np.stack([r + r * np.cos(t), y + r * np.sin(t)], 1).astype(np.float32)], 2 * r
        if c == ',':
            return [bez((u(.06, .12), -u(.02, .1)), (u(.06, .12), .06), (u(-.04, .04), u(.1, .22)))], .1
        if c == '!':
            h = u(.75, 1.05)
            return [vline(-h, -h * .28, .04, .05), s.drawn('.')[0][0]], .1
        if c == 'x':
            h = u(.56, .8) * k
            w = h * u(.75, 1.3)
            q = R.random()
            if q < .4: return [bez((0, -h), (w * .5, -h * u(.4, .6)), (w, 0)), bez((w, -h), (w * .5, -h * u(.4, .6)), (0, 0))], w
            if q < .8:  # two curves back to back
                m, e = w * .5, u(.1, .35) * w
                return [bez((e * .2, -h * u(.8, 1)), (m + e * .7, -h * 1.12), (m + e * .7, h * .12), (0, -h * u(0, .2))),
                        bez((w, -h * u(.8, 1)), (m - e * .7, -h * 1.12), (m - e * .7, h * .12), (w, -h * u(0, .2)))], w
            return [bez((0, -h * .9), (w * .45, -h * 1.15), (w * .5, h * .15), (w, -h * .08)),
                    bez((w * .97, -h * .95), (w * .6, -h * .7), (w * .35, -h * .2), (0, 0))], w
        if c == '1':
            h, q = u(.85, 1.1), R.random()
            stem = vline(-h, 0, 0, .05)
            if q < .6: stem = np.concatenate([np.array([[0, -h * u(.55, .85)]], np.float32), stem + [u(.12, .32), 0]]).astype(np.float32)
            return [stem] + ([hline(0, .5, 0, .04)] if q < .2 else []), max(.06, float(stem[:, 0].max()))
        if c == '7':
            h, w = u(.9, 1.05), u(.45, .65)
            a = [np.array([[0, -h], [w, -h * u(.95, 1.05)], [w * u(.1, .5), 0]], np.float32)]
            if R.random() < .6: a.append(hline(w * .15, w * .85, -h * .5, .05))
            return a, w
        if c in '/|':
            h, b = 1.25 * k, u(.05, .25)
            w = u(.3, .55) if c == '/' else 0
            return [np.array([[w, -h + b], [0, b]], np.float32)], max(w, .04)
        if c in '<>':
            w, h, y = .5 * k, u(.4, .6), -.4
            a = np.array([[w, y - h / 2], [0, y], [w, y + h / 2]], np.float32)
            if c == '>': a[:, 0] = w - a[:, 0]
            return [a], w

    def put(s, c):
        """(lines, width) of a symbol or word."""
        if c in WORDS: return s.word(c)
        if c == '−' or R.random() < s.DRAW.get(c, 0): return s.drawn(c)
        st, w, h = s.glyph(c)
        hh, b = SIZE[c]
        hh *= (s.low if hh < .8 else 1) * math.exp(R.gauss(0, s.jit))
        b += R.gauss(0, s.wand)
        k = hh / max(h, .6 if c == '·' else .15)
        k = min(k, 1.5 * max(hh, .5) / max(w, 1e-3))
        return [a * k + [0, -b - h * k] for a in st], w * k

    def word(s, c):
        out, x, tight, lift, last = [], 0, u(-.1, .14), R.random() < .5, None
        for ch in c:
            st, w, h = s.glyph(ch)
            hh, b = SIZE[ch]
            hh *= (s.low if hh < .8 else 1) * math.exp(R.gauss(0, s.jit * .7))
            k = min(hh / max(h, .2), .9 / max(w, 1e-3))
            st = [a * k + [x, -b - h * k + R.gauss(0, .02)] for a in st]
            if lift and last is not None and R.random() < .7:  # joined up
                q = min((a[i] for a in st for i in (0, -1)), key=lambda z: z[0])
                out.append(bez(last, (last + q) / 2 + [0, .08], q))
            out += st
            al = np.concatenate(st)
            last = al[al[:, 0].argmax()]
            x += w * k + tight
        return out, x - tight


FONTS = []


def fonts():
    if not FONTS:
        d = 'C:/Windows/Fonts/'
        for a, b in (('cambria.ttc', 'cambriai.ttf'), ('times.ttf', 'timesi.ttf'), ('times.ttf', 'timesi.ttf'), ('georgia.ttf', 'georgiai.ttf'),
                     ('arial.ttf', 'ariali.ttf'), ('calibri.ttf', 'calibrii.ttf'), ('pala.ttf', 'palai.ttf'), ('segoepr.ttf',) * 2,
                     ('Inkfree.ttf',) * 2, ('comic.ttf',) * 2, ('segoesc.ttf',) * 2, ('BRADHITC.TTF',) * 2, ('LHANDW.TTF',) * 2):
            if os.path.exists(d + a) and os.path.exists(d + b): FONTS.append((d + a, d + b))
    return FONTS


@functools.lru_cache(maxsize=4000)
def printed(path, ch):
    f = ImageFont.truetype(path, 96)
    base = -f.getbbox('1', anchor='ls')[1]
    l, t, r, b = f.getbbox(ch, anchor='ls')
    if base < 10 or r - l < 1 or b - t < 1: return None
    # a font without this symbol draws its empty box
    if bytes(f.getmask(ch)) == bytes(f.getmask('\uffff')) or bytes(f.getmask(ch)) == bytes(f.getmask('\u0378')): return None
    im = Image.new('L', (int(r - l) + 8, int(b - t) + 8))
    ImageDraw.Draw(im).text((4 - l, 4 - t), ch, font=f, fill=255, anchor='ls')
    cs, _ = cv2.findContours((np.array(im) > 127).astype(np.uint8), cv2.RETR_CCOMP, cv2.CHAIN_APPROX_NONE)
    out = [((c[:, 0, :] + [l - 4, t - 4]) / base).astype(np.float32) for c in cs if len(c) > 2]
    if not out: return None
    x0 = min(a[:, 0].min() for a in out)
    return [a - [x0, 0] for a in out], float(max(a[:, 0].max() for a in out) - x0)


class Print:
    """A book's letters: filled outlines."""
    def __init__(s):
        s.rom, s.it = R.choice(fonts())
        s.gap, s.loose, s.slant = u(.03, .12), 1, 0
        s.upright = R.random() < .25

    def put(s, c):
        f = s.it if c in 'xyefgh' and not s.upright else s.rom
        for path in (f, 'C:/Windows/Fonts/cambria.ttc'):
            g = printed(path, c)
            if g: return [a.copy() for a in g[0]], g[1]
        raise KeyError(c)


# ---------- putting it together ----------
SIGNS = '+−=×·÷<>≤≥'


class Page:
    def __init__(s, hand):
        s.h = hand
        s.syms = []  # [class, lines, baseline, em, filled]
        s.pr = isinstance(hand, Print)
        s.sup, s.up, s.fr, s.bar = u(.5, .78), u(.42, .85), u(.75, 1), u(.05, .25)

    def emit(s, c, lines, x, base, em, fill=False):
        s.syms.append([c, [np.asarray(a, np.float32) * em + [x, base] for a in lines], base, em, fill])

    def shift(s, a, b, dx, dy):
        for t in s.syms[a:b]:
            t[1] = [l + [dx, dy] for l in t[1]]
            t[2] += dy

    def box(s, a, b):
        al = np.concatenate([l for t in s.syms[a:b] for l in t[1]])
        return (*al.min(0), *al.max(0))

    def row(s, row, x, base, em):
        """Writes [row] from [x]; returns where it ends."""
        h, prev = s.h, None
        for i, n in enumerate(row):
            if isinstance(n, str):
                sign = n in SIGNS and prev and prev not in ('(', '−', '+', '=')
                if sign: x += u(.05, .32) * em * h.loose
                if (prev in WORDS and n != '(') or prev == ',': x += u(.08, .3) * em
                l, w = h.put(n)
                big = s.tall(row, i) if n in '()' else None
                if big:  # as tall as what's inside
                    al = np.concatenate(l)
                    t, b = al[:, 1].min(), al[:, 1].max()
                    k = big / (b - t)
                    f = min(1.5, math.sqrt(k))
                    l = [np.stack([a[:, 0] * f, (a[:, 1] - (t + b) / 2) * k - .42], 1) for a in l]
                    w *= f
                s.emit(n, l, x, base + (0 if s.pr else R.gauss(0, .035) * em), em, s.pr)
                x += (w + h.gap * (1 if s.pr else u(.5, 1.5))) * em
                if sign: x += u(.05, .3) * em * h.loose
                prev = n
                continue
            k = n[0]
            if k == 'pow':
                j = len(s.syms)
                e2 = em * s.sup * (1 if s.pr else u(.88, 1.12))
                # over a tall thing (a bracketed fraction), it goes up with it
                top = base - em * .68
                if j and s.syms[j - 1][0] in '()|': top = min(top, s.box(j - 1, j)[1] + .3 * em)
                lift = max(s.up * em * u(.85, 1.15), base - top - .25 * em)
                x2 = s.row(n[1], x - (0 if s.pr else u(0, .08) * em), base - lift, e2)
                low = s.box(j, len(s.syms))[3]
                if low > base - .3 * em: s.shift(j, len(s.syms), 0, base - .3 * em - low)
                x = x2 + .02 * em
            elif k == 'sub':
                x = s.row(n[1], x - .04 * em, base + u(.15, .38) * em, em * s.sup * u(.85, 1.05))
            elif k == 'frac': x = s.fraction(n, x, base, em)
            elif k == 'abs':
                a, x0 = len(s.syms), x
                s.emit('|', [np.array([[0, -1], [0, 0]], np.float32)], x, base, em)
                x = s.row(n[1], x + u(.1, .25) * em, base, em)
                B = s.box(a + 1, len(s.syms))
                t, b = min(B[1], base - .95 * em) - u(.02, .15) * em, max(B[3], base) + u(.02, .2) * em
                sl = 0 if s.pr else R.gauss(0, .06) * (b - t)
                s.syms[a][1] = [np.array([[x0 + sl, t], [x0, b]], np.float32)]
                x += u(.06, .2) * em
                s.emit('|', [np.zeros((2, 2), np.float32)], x, base, em)
                s.syms[-1][1] = [np.array([[x + sl, t], [x, b]], np.float32)]
                x += (h.gap + .05) * em
            else: x = s.root(n, x, base, em)
            prev = k
        return x

    def fraction(s, n, x, base, em):
        e2, a = em * s.fr, len(s.syms)
        x += u(.02, .15) * em
        mid = base - u(.34, .5) * em
        s.row(n[1], x, 0, e2)
        m = len(s.syms)
        s.row(n[2], x, 0, e2)
        z = len(s.syms)
        A, B = s.box(a, m), s.box(m, z)
        w, over, g = max(A[2] - A[0], B[2] - B[0]), s.bar * em * u(.5, 1.6), u(.08, .3) * em
        off = lambda: 0 if s.pr else R.gauss(0, .06) * em
        s.shift(a, m, x + over + (w - A[2] + A[0]) / 2 - A[0] + off(), mid - g - A[3])
        s.shift(m, z, x + over + (w - B[2] + B[0]) / 2 - B[0] + off(), mid + g - B[1])
        W2 = (w + 2 * over) / em
        s.emit('frac', [hline(0, W2, 0, 0 if s.pr else .05 + .015 * W2)], x, mid, em)
        s.syms[-1][2] = base
        return x + (W2 + u(.03, .18)) * em

    def root(s, n, x, base, em):
        if n[2]: x = s.row(n[2], x, base - u(.5, .8) * em, em * u(.42, .6)) - u(.02, .14) * em
        r = len(s.syms)
        s.emit('√', [np.zeros((2, 2), np.float32)], x, base, em)
        hook = u(.3, .62) * em
        xs = x + hook
        end = s.row(n[1], xs + u(.02, .2) * em, base, em)
        B = s.box(r + 1, len(s.syms))
        t, b = min(B[1], base - .8 * em) - u(.06, .28) * em, max(B[3], base) + u(-.05, .15) * em
        x1 = max(end, B[2]) + (u(-.02, .2) if R.random() < .9 else u(-.35, 0)) * em
        tall = b - t
        pts = [[x, b - tall * u(.32, .5)], [x + hook * .22, b - tall * u(.45, .6)], [x + hook * u(.45, .6), b],
               [xs + u(-.02, .08) * em, t + (0 if s.pr else R.gauss(0, .04) * em)]]
        if R.random() < .4: pts = pts[1:]
        bar = hline(pts[-1][0] / em, x1 / em, t / em, 0 if s.pr else .06) * em
        lines = [np.concatenate([np.array(pts, np.float32), bar])]
        if R.random() < .15: lines.append(np.array([bar[-1], bar[-1] + [0, u(.1, .25) * em]], np.float32))
        s.syms[r][1] = lines
        return x1 + u(.04, .15) * em

    def tall(s, row, i):
        """How tall this bracket is when what's inside it is tall; None for an ordinary one."""
        def h(r): return max([h1(n) for n in r] or [1])
        def h1(n):
            if isinstance(n, str): return 1
            if n[0] == 'pow': return 1.35 if h(n[1]) <= 1 else 1.8
            if n[0] == 'frac': return s.fr * (h(n[1]) + h(n[2])) + .5
            return h(n[1]) + .2
        step, d, j, inner = (1 if row[i] == '(' else -1), 0, i, []
        while 0 <= j < len(row):
            if row[j] == '(': d += 1
            if row[j] == ')': d -= 1
            if d == 0: break
            if j != i: inner.append(row[j])
            j += step
        v = h(inner) if inner else 1
        return v * u(1, 1.2) if v > 1.5 and R.random() < .88 else None


def normal(g):
    """The app's own clean-up, the same in all three languages: paper 0, ink up to 1."""
    h, w = g.shape
    C = 16
    if np.median(g) < 100: g = 255 - g
    gh, gw = -(-h // C), -(-w // C)
    bg = np.zeros((gh, gw), np.float32)
    for y in range(gh):
        for x in range(gw):
            c = np.sort(g[y * C:(y + 1) * C, x * C:(x + 1) * C].ravel())
            bg[y, x] = c[int(len(c) * .8)]
    # a cell that's nearly all ink takes its neighbours' paper
    for f in (np.max, np.mean):
        p = np.pad(bg, 1, mode='edge')
        bg = f([p[a:a + gh, b:b + gw] for a in range(3) for b in range(3)], axis=0)
    ys, xs = np.clip((np.arange(h) + .5) / C - .5, 0, gh - 1), np.clip((np.arange(w) + .5) / C - .5, 0, gw - 1)
    y0, x0 = np.floor(ys).astype(int), np.floor(xs).astype(int)
    y1, x1 = np.minimum(y0 + 1, gh - 1), np.minimum(x0 + 1, gw - 1)
    fy, fx = (ys - y0)[:, None], (xs - x0)[None]
    B = (bg[y0][:, x0] * (1 - fx) + bg[y0][:, x1] * fx) * (1 - fy) + (bg[y1][:, x0] * (1 - fx) + bg[y1][:, x1] * fx) * fy
    ink = np.clip(1 - g / np.maximum(B, 1), 0, 1)
    top = max(float(np.sort(ink.ravel())[int(ink.size * .985)]), .12)
    return np.clip(ink / top, 0, 1).astype(np.float32)


class Warp:
    """The whole sheet slanted, bent, tilted and seen from an angle."""
    def __init__(s, c0, slant):
        a = math.radians(R.gauss(0, 2.2))
        s.c0, s.sl, s.ca, s.sa = c0, slant, math.cos(a), math.sin(a)
        s.px, s.py = (R.gauss(0, .006), R.gauss(0, .012)) if R.random() < .5 else (0, 0)
        s.wv, s.wl, s.ph, s.asp = R.gauss(0, .05), u(3, 12), u(0, 6), u(.88, 1.14)

    def __call__(s, a):
        a = np.asarray(a, np.float64) - s.c0
        x, y = a[:, 0] * s.asp - s.sl * a[:, 1], a[:, 1] + s.wv * np.sin(a[:, 0] / s.wl * 6.28 + s.ph)
        x, y = x * s.ca - y * s.sa, x * s.sa + y * s.ca
        d = 1 + s.px * x + s.py * y
        return np.stack([x / d, y / d], 1)


RAW = [None]  # the last photo as taken


def sample(bank, tight=None, tries=0):
    """(ink HxW, symbols [(class, l, t, r, b, baseline, em)], the row written)."""
    row = whole()
    if count(row) > 34: return sample(bank, tight, tries + 1)
    pr = R.random() < .2
    hand = Print() if pr else Hand(bank)
    pg = Page(hand)
    pg.row(row, 0, 0, 1.0)
    syms = pg.syms
    al = np.concatenate([l for t in syms for l in t[1]])
    warp = Warp((al.min(0) + al.max(0)) / 2, hand.slant)
    for t in syms:
        a = np.concatenate(t[1])
        # the line it's written on, under its own middle
        foot = warp(np.array([[(a[:, 0].min() + a[:, 0].max()) / 2, t[2]]]))[0, 1]
        t[1], t[2] = [warp(l) for l in t[1]], float(foot)
    al = np.concatenate([l for t in syms for l in t[1]])
    lo, hi = al.min(0), al.max(0)
    w, h = hi - lo
    # how it was cropped
    if tight is None: tight = R.random() < .6
    m = [u(.08, .45) if tight else u(.1, 1.8) for _ in range(4)]
    cw, ch = w + m[0] + m[1], h + m[2] + m[3]
    s = min(W / cw, H / ch, 80 * (1 if R.random() < .7 else 1.3))
    if min(t[3] for t in syms) * s < 8.5 and tries < 20: return sample(bank, tight, tries + 1)
    nw, nh = min(W, math.ceil(cw * s)), min(H, math.ceil(ch * s))
    off = np.array([m[0], m[2]]) - lo
    SS = 3
    ink = np.zeros((nh * SS, nw * SS), np.uint8)
    pen = u(.035, .15) if R.random() < .85 else u(.02, .05)
    th = max(1, int(round(pen * s * SS)))

    def draw(lines, fill):
        P = [np.round((np.asarray(l) + off) * s * SS * 16).astype(np.int32).reshape(-1, 1, 2) for l in lines]
        if fill: cv2.fillPoly(ink, P, 255, cv2.LINE_AA, 4)
        else: cv2.polylines(ink, P, False, 255, th, cv2.LINE_AA, 4)

    out = []
    for c, lines, base, em, fill in syms:
        draw(lines, fill)
        a = (np.concatenate(lines) + off) * s
        l, t = a.min(0)
        r, b = a.max(0)
        hw = 0 if fill else pen * s / 2
        out.append((CID[c], l - hw, t - hw, r + hw, b + hw, (base + off[1]) * s, em * s))
    # other writing at the edges of the crop
    if not tight and R.random() < .55:
        h2 = hand if pr else Hand(bank)
        for side in (0, 1):
            if R.random() < .5: continue
            yy = lo[1] - u(.25, .8) if side == 0 else hi[1] + u(.9, 1.5)
            x = lo[0] - 1
            while x < hi[0] + 1.5:
                if pr or R.random() < .7: L, gw = h2.put(R.choice('0123456789xyefgh=+'))
                else:
                    st, gw, gh = bank.get('other')
                    L, gw = [a * .9 + [0, -.9 * gh] for a in st], gw * .9
                draw([np.asarray(a) + [x, yy] for a in L], pr)
                x += gw + (u(.05, .2) if R.random() < .8 else u(.4, .9))
    I = cv2.resize(ink, (nw, nh), interpolation=cv2.INTER_AREA).astype(np.float32) / 255
    full = np.zeros((H, W), np.float32)
    raw = photo(I, s, pr)
    RAW[0] = raw
    full[:nh, :nw] = normal(raw)
    return full, out, row


def photo(I, s, pr):
    h, w = I.shape
    noise = lambda sd: cv2.GaussianBlur(np.random.randn(h, w).astype(np.float32), (0, 0), sd)
    if R.random() < .35: I = np.clip(I * (1 + u(.3, 1.2) * noise(u(.6, 2.5))), 0, 1)
    dark = u(.35, .95) if R.random() < .9 else u(.18, .4)
    g = np.ones((h, w), np.float32)
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    r = R.random()
    if r < .52 and not (pr and r < .4):  # ruled or squared paper
        sp = s * u(.35, 2.2) if r < .28 else s * u(.7, 2.6)
        tw, tilt = u(.4, 1.6), R.gauss(0, .015)
        def lines(v, o): return np.clip(tw / 2 + .5 - np.abs((v + o) % sp - sp / 2), 0, 1)
        L = lines(yy + tilt * xx, u(0, sp))
        if r < .28: L = np.maximum(L, lines(xx - tilt * yy, u(0, sp)))
        elif R.random() < .3: L = np.maximum(L, (np.abs(xx - u(0, w * .2)) < .8).astype(np.float32))
        g *= 1 - u(.04, .45) * dark * L
    elif r < .58:  # dots
        sp = s * u(.4, 1.2)
        d = np.hypot((yy + u(0, sp)) % sp - sp / 2, (xx + u(0, sp)) % sp - sp / 2)
        g *= 1 - u(.1, .5) * dark * np.clip(1.3 - d, 0, 1)
    g *= 1 - dark * I
    if R.random() < .25:  # the other side showing through
        g *= 1 - u(.02, .14) * cv2.GaussianBlur(np.roll(I[:, ::-1], int(u(-9, 9)), 0), (0, 0), 1.5)
    if R.random() < .07: g = 1.12 - g  # a board, or a dark screen
    t = u(0, 6.28)
    light = 1 - u(0, .45) * ((xx * math.cos(t) / w + yy * math.sin(t) / h) * .5 + .5)
    if R.random() < .25:  # a shadow's edge
        e = xx * math.cos(t) + yy * math.sin(t)
        light *= 1 - u(.1, .45) / (1 + np.exp(-np.clip((e - u(float(e.min()), float(e.max()))) / u(2, 40), -30, 30)))
    g = g * light * u(140, 250)
    if R.random() < .4: g *= 1 + noise(u(.8, 2)) * u(0, .06)
    if R.random() < .6: g = cv2.GaussianBlur(g, (0, 0), u(.3, 1.3))
    if R.random() < .12:  # a shaky hand
        n = R.randint(1, 2)
        K = np.zeros((5, 5), np.float32)
        cv2.line(K, (2 - n, R.randint(1, 3)), (2 + n, R.randint(1, 3)), 1)
        g = cv2.filter2D(g, -1, K / K.sum(), borderType=cv2.BORDER_REPLICATE)
    g = g + np.random.randn(h, w).astype(np.float32) * u(0, 7)
    g = np.clip(g, 0, 255).astype(np.uint8)
    if R.random() < .5: g = cv2.imdecode(cv2.imencode('.jpg', g, [1, R.randint(35, 90)])[1], 0)
    return g.astype(np.float32)


if __name__ == '__main__':
    b = Bank(sys.argv[1] if len(sys.argv) > 1 else 'train')
    R.seed(3)
    np.random.seed(3)
    t = time.time()
    ims = []
    for i in range(24):
        I, o, row = sample(b)
        v = cv2.cvtColor((255 - I * 255).astype(np.uint8), cv2.COLOR_GRAY2BGR)
        if i % 2:
            for c, l, tt, r, bb, base, em in o:
                cv2.rectangle(v, (int(l), int(tt)), (int(r), int(bb)), (60, 60, 230), 1)
                cv2.line(v, (int(l), int(base)), (int(r), int(base)), (200, 120, 0), 1)
        ims.append(cv2.copyMakeBorder(v, 2, 2, 2, 2, cv2.BORDER_CONSTANT, value=(255, 200, 120)))
    print((time.time() - t) / 24)
    cv2.imwrite('sheet.png', np.vstack([np.hstack(ims[i:i + 3]) for i in range(0, 24, 3)]))
