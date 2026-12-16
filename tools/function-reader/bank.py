"""Turns the small handwritten pictures (HASYv2, EMNIST) into pen lines: bank.pkl = {split: {class: [(strokes, aspect)]}}."""
import csv, gzip, pickle, sys, random
from multiprocessing import Pool
import numpy as np, cv2
from skimage.morphology import skeletonize

UP = 4

def trace(sk):
    h, w = sk.shape
    pts = set(map(tuple, np.argwhere(sk)))
    def nb(p):
        out = []
        for dy, dx in ((0,1),(1,0),(0,-1),(-1,0),(1,1),(1,-1),(-1,1),(-1,-1)):
            q = (p[0]+dy, p[1]+dx)
            if q in pts:
                # a diagonal step only where there's no way round by a straight one
                if dy and dx and ((p[0]+dy, p[1]) in pts or (p[0], p[1]+dx) in pts): continue
                out.append(q)
        return out
    N = {p: nb(p) for p in pts}
    nodes = {p for p in pts if len(N[p]) != 2}
    used = set(); lines = []
    def walk(a, b):
        line = [a, b]; used.add((a, b)); used.add((b, a))
        while b not in nodes:
            n = [q for q in N[b] if (b, q) not in used]
            if not n: break
            used.add((b, n[0])); used.add((n[0], b)); line.append(n[0]); b = n[0]
        return line
    for p in nodes:
        for q in N[p]:
            if (p, q) not in used: lines.append(walk(p, q))
    for p in pts:
        for q in N[p]:
            if (p, q) not in used: lines.append(walk(p, q))
    deg = {p: len(N[p]) for p in pts}
    return lines, deg, [p for p in pts if not N[p]]

def vector(img):
    """img: ink bright, 0..255."""
    big = cv2.resize(img, None, fx=UP, fy=UP, interpolation=cv2.INTER_CUBIC)
    big = cv2.GaussianBlur(big, (0, 0), 1.6) > 110
    if big.sum() < 20: return None
    sk = skeletonize(big)
    width = big.sum() / max(sk.sum(), 1)
    lines, deg, dots = trace(sk)
    # a crossing the thinning pulled into two: back to one point
    move = {}
    for l in lines:
        if deg[l[0]] > 2 and deg[l[-1]] > 2 and l[0] != l[-1] and 2 < len(l) < width * 1.25:
            m = ((l[0][0] + l[-1][0]) / 2, (l[0][1] + l[-1][1]) / 2)
            move[l[0]] = move[l[-1]] = m
    out = []
    for l in lines:
        # little spurs the thinning leaves
        if len(l) < width * 0.7 and len(lines) > 1 and (deg[l[0]] == 1) != (deg[l[-1]] == 1): continue
        if l[0] in move and l[-1] in move and move[l[0]] == move[l[-1]] and len(l) < width * 1.25: continue
        a = np.array(l, np.float32)
        for end, p in ((0, l[0]), (-1, l[-1])):
            if p in move:  # bends over to it gradually
                n = min(len(a), int(width * 1.5) + 2); f = np.linspace(1, 0, n)[:, None] ** 1.2; d = np.array(move[p], np.float32) - a[end]
                if end == 0: a[:n] += d * f
                else: a[-n:] += (d * f)[::-1]
        a = a[:, ::-1]
        if len(a) > 6:
            k = np.ones(5) / 5
            p = np.pad(a, ((2, 2), (0, 0)), mode='edge')
            q = np.stack([np.convolve(p[:, i], k, 'valid') for i in (0, 1)], 1)
            q[0], q[-1] = a[0], a[-1]
            a = np.concatenate([q[::3], q[-1:]])
        out.append(a.astype(np.float32))
    # only if drawn with one pen it's the same picture (no filled-in loops)
    back = np.zeros(big.shape, np.uint8)
    cv2.polylines(back, [np.round(a * 16).astype(np.int32).reshape(-1, 1, 2) for a in out], False, 1, max(1, round(width)), cv2.LINE_8, 4)
    for d in dots: cv2.circle(back, (d[1], d[0]), max(1, round(width / 2)), 1, -1)
    if (back.astype(bool) & big).sum() < .74 * (back.astype(bool) | big).sum(): return None
    if cv2.distanceTransform(big.astype(np.uint8), cv2.DIST_L2, 5).max() * 2 > width * 1.75 + 2: return None
    for d in dots: out.append(np.array([[d[1], d[0]], [d[1], d[0] + 1]], np.float32))
    if not out: return None
    al = np.concatenate(out); lo, hi = al.min(0), al.max(0)
    w, hh = hi - lo
    s = max(w, hh, 1)
    return [((a - lo) / s).astype(np.float32) for a in out], float(w / s), float(hh / s)

def parted(img):
    """A crossing that thins into two joints well apart: it would read as another letter."""
    big = cv2.GaussianBlur(cv2.resize(img, None, fx=UP, fy=UP, interpolation=cv2.INTER_CUBIC), (0, 0), 1.6) > 110
    sk = skeletonize(big); width = big.sum() / max(sk.sum(), 1); lines, deg, _ = trace(sk)
    return any(deg[l[0]] > 2 and deg[l[-1]] > 2 and l[0] != l[-1] and len(l) >= width * 1.25 for l in lines)

def job(t):
    c, img = t
    try:
        if c in 'x×+' and len(c) == 1 and parted(img): return c, None
        return c, vector(img)
    except Exception: return c, None

HASY = {**{str(d): str(d) for d in range(10)}, 'x':'x','e':'e','y':'y','f':'f','g':'g','h':'h','\\pi':'π','\\times':'×','\\cdot':'·','\\leq':'≤','\\leqslant':'≤','\\geq':'≥','\\geqslant':'≥','<':'<','>':'>','+':'+','\\%':'%','\\div':'÷','/':'/','\\mid':'|','|':'|','\\circ':'°','\\degree':'°','[':'[',']':']','\\sqrt{}':'√',
        's':'s','i':'i','n':'n','c':'c','o':'o','t':'t','a':'a','l':'l','r':'r','p':'p','\\ell':'l'}
OTHER = ['\\alpha','\\beta','\\sum','\\Delta','\\theta','\\lambda','\\mu','\\omega','\\int','\\in','\\infty','\\phi','A','B','C','R','N','M','k','m','b','d','q','u','v','w','z','\\rightarrow','\\approx']

def main():
    jobs = {'train': [], 'test': []}
    names = {}
    for r in csv.DictReader(open('data/hasy/x/hasy-data-labels.csv', encoding='utf-8')):
        c = HASY.get(r['latex']) or ('other' if r['latex'] in OTHER else None)
        if c is None: continue
        g = cv2.imread('data/hasy/x/' + r['path'], 0)
        # whole writers are kept apart for testing
        jobs['test' if int(r['user_id']) % 10 == 0 else 'train'].append((c, 255 - g))
    want = set('0123456789xeyfghsincotalrp')
    for split, cap in (('train', 9000), ('test', 1200)):
        I = gzip.open(f'data/emnist/x/gzip/emnist-byclass-{split}-images-idx3-ubyte.gz').read()
        L = np.frombuffer(gzip.open(f'data/emnist/x/gzip/emnist-byclass-{split}-labels-idx1-ubyte.gz').read(), np.uint8, offset=8)
        X = np.frombuffer(I, np.uint8, offset=16).reshape(-1, 28, 28)
        for lab in range(62):
            ch = chr(48 + lab) if lab < 10 else chr(65 + lab - 10) if lab < 36 else chr(97 + lab - 36)
            if ch not in want: continue
            idx = np.flatnonzero(L == lab); np.random.seed(lab); np.random.shuffle(idx)
            for i in idx[:cap if ch not in 'xy' else 99999]: jobs[split].append((ch, np.pad(X[i].T, 2)))
    bank = {}
    with Pool(11) as p:
        for split, js in jobs.items():
            b = {}
            for c, v in p.imap_unordered(job, js, chunksize=200):
                if v: b.setdefault(c, []).append(v)
            bank[split] = b
            print(split, {k: len(v) for k, v in sorted(b.items())}, flush=True)
    # flat arrays, so every worker can share one copy from disk
    pts, ends, glyphs, index = [], [], [], {}
    n = 0
    for split, b in bank.items():
        for c, gs in b.items():
            first = len(glyphs)
            for strokes, w, h in gs:
                a = len(ends)
                for s in strokes:
                    pts.append(s); n += len(s); ends.append(n)
                glyphs.append((a, len(ends), w, h))
            index[split + c] = (first, len(glyphs))
    np.save('bank_pts.npy', np.concatenate(pts).astype(np.float32)); np.save('bank_ends.npy', np.array(ends, np.int64))
    np.save('bank_glyphs.npy', np.array(glyphs, np.float64)); pickle.dump(index, open('bank_index.pkl', 'wb'))

if __name__ == '__main__': main()
