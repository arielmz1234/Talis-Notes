"""From what the network saw to a function's text, the way the apps do it (FunctionReader.kt, FunctionReader.swift)."""
import math
import numpy as np
from gen import CLASSES, CID, WORDS

ST = 4
SIGNS = set('+−=×·÷/<>≤≥')
TRIG = ('sin', 'cos', 'tan')


class Sym:
    __slots__ = ('c', 'p', 'alts', 'l', 't', 'r', 'b', 'base', 'em', 'kids', 'kids2')

    def __init__(s, c, p, alts, l, t, r, b, base, em):
        s.c, s.p, s.alts, s.l, s.t, s.r, s.b, s.base, s.em = c, p, alts, l, t, r, b, base, em
        s.kids, s.kids2 = [], []

    cx = property(lambda s: (s.l + s.r) / 2)
    cy = property(lambda s: (s.t + s.b) / 2)
    w = property(lambda s: s.r - s.l)

    def copy(s, c=None):
        return Sym(c or s.c, s.p, s.alts, s.l, s.t, s.r, s.b, s.base, s.em)


# ---------- what was seen ----------
def found(cls, geo, ink, least=.3):
    """cls: [classes, h, w] 0..1; geo [6, h, w]. Every symbol once, with its other possible readings."""
    n, h, w = cls.shape
    best = cls.max(0)
    out = []
    for y in range(h):
        for x in range(w):
            p = best[y, x]
            if p < least: continue
            around = best[max(0, y - 1):y + 2, max(0, x - 1):x + 2]
            if around.max() > p: continue
            px, py = (x + .5) * ST, (y + .5) * ST
            g = geo[:, y, x]
            em = math.exp(min(6., float(g[5])))
            l, t, r, b = px - math.exp(min(7., g[0])), py - math.exp(min(6., g[1])), px + math.exp(min(7., g[2])), py + math.exp(min(6., g[3]))
            # another reading may be strongest one cell over
            near = cls[:, max(0, y - 1):y + 2, max(0, x - 1):x + 2].reshape(n, -1).max(1)
            order = np.argsort(-near)[:4]
            first = int(cls[:, y, x].argmax())
            alts = [(CLASSES[int(i)], float(near[i])) for i in order if int(i) != first and near[i] > .015]
            out.append(Sym(CLASSES[first], float(p), alts, l, t, r, b, py + float(g[4]) * em, em))
    out.sort(key=lambda s: -s.p)
    keep = []
    for s in out:
        if all(not same(s, k) for k in keep): keep.append(s)
    # letters read inside a name that was read whole
    words = [k for k in keep if k.c in WORDS]
    keep = [s for s in keep if not any(w is not s and (s.c not in WORDS or s.w < w.w) and s.c not in ('√', 'frac') and w.p > s.p * .6
                                       and w.l - .1 * w.em < s.cx < w.r + .05 * w.em and w.t < s.cy < w.b and s.em > .6 * w.em for w in words)]
    for s in keep:
        if s.c in ('frac', '√', '−'): follow(s, ink, keep)
    return keep


def same(a, b):
    """Two readings of one piece of ink."""
    iw = min(a.r, b.r) - max(a.l, b.l)
    ih = min(a.b, b.b) - max(a.t, b.t)
    if iw <= 0 or ih <= 0: return False
    inter = iw * ih
    A, B = a.w * (a.b - a.t), b.w * (b.b - b.t)
    if inter / (A + B - inter) > .5: return True
    if '√' in (a.c, b.c) or 'frac' in (a.c, b.c): return False
    em = min(a.em, b.em)
    return abs(a.cx - b.cx) < .16 * em and abs(a.cy - b.cy) < .2 * em and inter > .6 * min(A, B)


def follow(s, ink, all=()):
    """A bar's ends, and a root's, are read off the ink: the network only knows roughly."""
    h, w = ink.shape
    if s.c == '√': x0, y0 = int((s.l * .35 + s.r * .65)), s.t + .06 * s.em
    else: x0, y0 = int(s.cx), s.cy
    reach = max(3, int(.22 * s.em))

    def top(x, y, span):
        """The ink nearest [y] in this column, within [span]: its middle; None if there's none."""
        a, b = max(0, int(y - span)), min(h - 1, int(y + span))
        bestd, at = 1e9, None
        for v in range(a, b + 1):
            if ink[v, x] > .4 and abs(v + .5 - y) < bestd: bestd, at = abs(v + .5 - y), v
        if at is None: return None
        u = d = at
        while u > 0 and ink[u - 1, x] > .4 and at - u < reach: u -= 1
        while d < h - 1 and ink[d + 1, x] > .4 and d - at < reach: d += 1
        return (u + d + 1) / 2

    start = None
    for k in range(0, int(max(4, s.w / 4)), 2):
        for x in (x0 + k, x0 - k):
            if 0 <= x < w and (y := top(x, y0, reach)) is not None:
                start = (x, y)
                break
        if start: break
    if not start: return
    ends = []
    for step in (-1, 1):
        x, y, last, miss = start[0], start[1], start[0], 0
        while 0 <= x + step < w:
            x += step
            v = top(x, y, 2.5)
            if v is None:
                miss += 1
                if miss > 3: break
                continue
            miss = 0
            y += max(-.8, min(.8, v - y)) * .7
            last = x
        ends.append(last)
    l, r = ends[0], ends[1] + 1
    if s.c == '√':
        if r > s.l + .5 * s.em and abs(r - s.r) < max(.9 * s.em, .45 * s.w): s.r = r
    else:
        # A sign beside the bar that touches it isn't part of it.
        for o in all:
            if o is s or o.c not in ('+', '=', '−', '·', '×', '÷') or abs(o.cy - s.cy) > .3 * s.em or o.w > s.w: continue
            if o.cx < s.l + .25 * s.em: l = max(l, o.r)
            elif o.cx > s.r - .25 * s.em: r = min(r, o.l)
        if r - l > .5 * s.w and r - l < 2.2 * s.w: s.l, s.r = min(s.cx, l), max(s.cx, r)


# ---------- what it says ----------
class Level:
    """A row being written: the main one, or a power's."""
    def __init__(s, base, em, kind): s.base, s.em, s.kind, s.out = base, em, kind, []


def text(syms):
    syms = [s.copy() for s in syms]
    holders = [s for s in syms if s.c in ('frac', '√')]
    for s in syms:
        home = None
        for k in sorted(holders, key=lambda k: k.w):
            if k is s or k.w <= s.w and s in holders: continue
            side = holds(k, s, syms, holders)
            if side:
                home = (k, side)
                break
        if home: (home[0].kids if home[1] == 1 else home[0].kids2).append(s)
        s_home[id(s)] = home
    top = [s for s in syms if s_home[id(s)] is None]
    s_home.clear()
    return tidy(row(top), True)


s_home = {}


def holds(k, s, syms, holders):
    """1: over the bar, or under the root; 2: under the bar; 0: neither."""
    if k.c == '√':
        return 1 if k.l + min(.2 * k.em, .2 * k.w) < s.cx < k.r + .08 * k.em and k.t - .1 * k.em < s.cy < k.b + .25 * k.em and s.r > k.l + .35 * k.em and s.r < k.r + .6 * s.w else 0
    y = k.cy
    if not over(k, s) or s.c == ',': return 0
    # beside the bar, not over or under it
    if s.c in SIGNS and abs(s.cy - y) < .16 * k.em: return 0
    if s.c in ('(', ')', '|') and min(y - s.t, s.b - y) > .3 * k.em: return 0
    up = s.cy < y
    # a wider bar (or a root's) between them keeps it
    for o in holders:
        if o is k or o is s or o.w <= k.w or not o.l < s.cx < o.r: continue
        line = o.cy if o.c == 'frac' else o.t
        if min(s.cy, y) < line < max(s.cy, y): return 0
    # reached from the bar without a jump: by itself, or over what's nearer
    edge = y
    inside = sorted((o for o in syms if o is not k and over(k, o) and o.c != ',' and (o.cy < y) == up), key=lambda o: abs(o.cy - y))
    for o in inside:
        gap = edge - o.b if up else o.t - edge
        if gap > .75 * k.em: return 0
        edge = min(edge, o.t) if up else max(edge, o.b)
        if o is s: return 1 if up else 2
    return 0


def over(k, s):
    """Whether [s] is above or below the bar [k], not past its ends."""
    return k.l - .12 * k.em < s.cx < k.r + .12 * k.em or min(s.r, k.r) - max(s.l, k.l) > .45 * s.w


def baseable(out):
    """Whether a power can sit on what was last written."""
    if not out: return False
    c = out[-1]
    return c[-1] not in SIGNS and c not in ('(', ',', '.') and not c.startswith('^')


def row(syms):
    if not syms: return []
    syms = sorted(syms, key=lambda s: s.l if s.c in ('frac', '√') or s.c in WORDS else max(s.l, s.cx - .25 * s.em))
    # a root's index: small, up at its hook
    taken = {}
    for k in syms:
        if k.c != '√': continue
        small = [s for s in syms if s is not k and s.c not in ('√', 'frac') and s.em < .78 * k.em and s.base < k.base - .2 * k.em and k.l - .9 * k.em < s.cx < k.l + .45 * k.em]
        small = [s for s in small if s.r > k.l - .16 * k.em or any(o.r > k.l - .16 * k.em and o.l - s.r < .3 * k.em for o in small)]
        if small: taken[id(k)] = small
    gone = {id(s) for v in taken.values() for s in v}
    syms = [s for s in syms if id(s) not in gone]
    levels = []
    prev = None
    for s in syms:
        if not levels: levels.append(Level(s.base, s.em, ''))
        else:
            best, cost = None, 1e9
            for i, L in enumerate(levels[:1] if s.c == ',' else levels):
                # the line drifts with a tilted page; what's far along may be off
                dy, q = (s.base - L.base) / L.em, math.log(s.em / L.em)
                v = 5 * dy * dy + 2.2 * q * q + (.05 if i < len(levels) - 1 and s.c in SIGNS else 0)
                if L.kind == '_' and prev and s.c == '(' : v += 1
                if v < cost: best, cost = ('at', i), v
            L = levels[-1]
            if baseable(L.out) and s.c not in ('+', '=', '×', '÷', '/', '<', '>', '≤', '≥', ',', ')', '·', '%', '°', '!'):
                lift, q = (L.base - s.base) / L.em, math.log(s.em / L.em)
                want = max(.62, (L.base - prev.t) / L.em - .35)
                off = max(0, abs(lift - want) - .12)
                v = 3.2 * off * off + 2.2 * (q + .42) ** 2
                if lift > .18 and v < cost: best, cost = ('up', 0), v
                if L.out[-1] == 'log':
                    v = 4 * max(0, abs(lift + .27) - .1) ** 2 + 2.2 * (q + .42) ** 2
                    if lift < -.05 and v < cost: best, cost = ('down', 0), v
            if best[0] == 'at':
                while len(levels) > best[1] + 1: close(levels)
            else: levels.append(Level(s.base, s.em, '^' if best[0] == 'up' else '_'))
        L = levels[-1]
        if s.c not in ('·', '.', ',', '°'): L.base, L.em = L.base * .35 + s.base * .65, L.em * .7 + s.em * .3
        L.out.append(piece(s, taken.get(id(s))))
        prev = s
    while len(levels) > 1: close(levels)
    return levels[0].out


def close(levels):
    L = levels.pop()
    levels[-1].out.append(L.kind + '{' + tidy(L.out, False) + '}')


def piece(s, index):
    if s.c == 'frac':
        a, b = tidy(row(s.kids), False), tidy(row(s.kids2), False)
        return '\\f{' + a + '}{' + b + '}' if a and b else a or b or '−'
    if s.c == '√':
        return '\\r{' + (tidy(row(index), False) if index else '') + '}{' + tidy(row(s.kids), False) + '}'
    return s.c


def tidy(out, main):
    """Pieces to the app's own text."""
    out = list(out)
    if main and len(out) > 2 and out[0] in ('x', 'y', '4', '9', 'g') and out[1] == '=': out[0] = 'y'
    # only x goes into these functions: a y further on is a quickly written x
    led = main and len(out) > 1 and out[0] == 'y' and out[1] == '='
    out = [('x' if c == 'y' and not (led and i == 0) else c) for i, c in enumerate(out)]
    # upright lines in pairs are an absolute value
    bars = [i for i, c in enumerate(out) if c == '|']
    if len(bars) % 2: out[bars.pop()] = '1'
    for a, b in reversed([(bars[i], bars[i + 1]) for i in range(0, len(bars), 2)]):
        inner = ''.join(out[a + 1:b])
        if inner: out[a:b + 1] = ['\\a{' + inner + '}']
    i = 0
    while i < len(out):
        c = out[i]
        if c == 'arc' and i + 1 < len(out) and out[i + 1] in TRIG: out[i:i + 2] = ['a' + out[i + 1]]
        elif c in TRIG and i + 1 < len(out) and out[i + 1] == '^{−1}': out[i:i + 2] = ['a' + c]
        elif c == 'log' and i + 1 < len(out) and out[i + 1].startswith('_{'): out[i:i + 2] = ['\\l' + out[i + 1][1:]]
        elif c.startswith('_{'): out[i] = c[2:-1]
        elif c == '.' and not (i + 1 < len(out) and out[i + 1] in '0123456789'): out[i] = '·'
        i += 1
    if out and out[-1] == '·': out.pop()
    return ''.join(out)


# ---------- putting right what can't be ----------
def sound(t):
    """Whether it could be a function: brackets closed, nothing empty, no sign without a number."""
    if not t: return False
    if '{}' in t.replace('\\r{}', ''): return False
    depth = 0
    for c in t:
        if c == '(': depth += 1
        if c == ')':
            depth -= 1
            if depth < 0: return False
    if depth: return False
    u = t
    for w in ('asin', 'acos', 'atan', 'arc', *WORDS): u = u.replace(w, 'F')
    ops = '+−×·÷/=<>≤≥,'
    for i, c in enumerate(u):
        nxt = u[i + 1] if i + 1 < len(u) else ''
        if c in ops and (nxt == '' or nxt in ops.replace('−', '') + ')}' or (nxt == '−' and c in '+−')): return False
        if c in ops.replace('−', '') and (i == 0 or u[i - 1] in '({'): return False
        if c == '(' and nxt == ')': return False
        if c == 'F' and nxt in ('', ')', '}', *ops.replace('−', '')): return False
        if c == '.' and not nxt.isdigit(): return False
    if u.count('=') > 1 or ('=' in u and not (u.startswith('y=') or u[:5] in ('f(x)=', 'g(x)=', 'h(x)='))): return False
    return True


def read(syms, ok=sound):
    """The reading, and if it can't be a function, the likeliest one near it that can."""
    first = text(syms)
    if ok(first): return first
    swaps = []
    for s in syms:
        for c, p in s.alts: swaps.append((math.log(s.p / p) if p > 0 else 99, s, c))
        if s.p < .55: swaps.append((.6 + 2.5 * max(0, s.p - .3) / .25, s, None))  # perhaps it's nothing at all
    swaps.sort(key=lambda v: v[0])
    tries = [(a[0], [a]) for a in swaps[:24]] + [(a[0] + b[0], [a, b]) for i, a in enumerate(swaps[:9]) for b in swaps[i + 1:9] if a[1] is not b[1]]
    tries.sort(key=lambda v: v[0])
    for _, ch in tries:
        m = {id(s): c for _, s, c in ch}
        t = text([s.copy(m[id(s)]) if id(s) in m else s for s in syms if m.get(id(s), 1) is not None])
        if ok(t): return t
    return first


# ---------- the truth, for the tests ----------
def truth(r, main=True):
    """What gen.py wrote, as text."""
    out = []
    for n in r:
        if isinstance(n, str): out.append(n)
        elif n[0] == 'pow': out.append('^{' + truth(n[1], False) + '}')
        elif n[0] == 'sub': out.append('_{' + truth(n[1], False) + '}')
        elif n[0] == 'frac': out.append('\\f{' + truth(n[1], False) + '}{' + truth(n[2], False) + '}')
        elif n[0] == 'root': out.append('\\r{' + (truth(n[2], False) if n[2] else '') + '}{' + truth(n[1], False) + '}')
        elif n[0] == 'abs': out.append('\\a{' + truth(n[1], False) + '}')
    return tidy(out, main)
