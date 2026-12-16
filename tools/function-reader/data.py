import random, numpy as np, math
from multiprocessing import shared_memory, Process, Queue
from gen import *
ST = 4; GW, GH = W // ST, H // ST
ROOT, BAR = CID['√'], CID['frac']

def target(out):
    """Heat per class, and at each symbol's own cell: how far each side is (log), where its line is, its size."""
    hm = np.zeros((len(CLASSES), GH, GW), np.float32); geo = np.zeros((6, GH, GW), np.float32); mask = np.zeros((GH, GW), np.float32)
    for c, l, t, r, b, base, em in sorted(out, key=lambda o: -(o[3] - o[1])):
        ax = (l + r) / 2 if c != ROOT else l + min((r - l) / 2, .35 * em); ay = (t + b) / 2
        cx, cy = min(GW - 1, max(0, int(ax / ST))), min(GH - 1, max(0, int(ay / ST)))
        px, py = (cx + .5) * ST, (cy + .5) * ST
        geo[:, cy, cx] = [math.log(max(px - l, 1)), math.log(max(py - t, 1)), math.log(max(r - px, 1)), math.log(max(b - py, 1)), (base - py) / em, math.log(em)]
        mask[cy, cx] = 1
        sx, sy = max(.45, min(r - l, 1.2 * em) / ST / 7), max(.45, min(b - t, 1.2 * em) / ST / 7)
        if c == BAR: sx = max(sx, (r - l) / ST / 14)
        x0, x1, y0, y1 = max(0, int(cx - 3 * sx)), min(GW, int(cx + 3 * sx) + 1), max(0, int(cy - 3 * sy)), min(GH, int(cy + 3 * sy) + 1)
        yy, xx = np.mgrid[y0:y1, x0:x1]
        g = np.exp(-((xx - cx) ** 2 / (2 * sx * sx) + (yy - cy) ** 2 / (2 * sy * sy)))
        hm[c, y0:y1, x0:x1] = np.maximum(hm[c, y0:y1, x0:x1], np.minimum(g, .98)); hm[c, cy, cx] = 1
    return hm, geo, mask

SHAPES = [('x', (1, H, W), np.uint8), ('h', (len(CLASSES), GH, GW), np.uint8), ('g', (6, GH, GW), np.float32), ('m', (GH, GW), np.float32)]

def views(buf, bs):
    out, at = [], 0
    for _, sh, ty in SHAPES:
        v = np.ndarray((bs, *sh), ty, buf, at); out.append(v); at += v.nbytes
    return out, at

def work(names, bs, free, ready, seed):
    import cv2; cv2.setNumThreads(0)
    random.seed(seed); np.random.seed(seed); b = Bank('train')
    mem = [shared_memory.SharedMemory(n) for n in names]; vs = [views(m.buf, bs)[0] for m in mem]
    while True:
        k = free.get()
        if k is None: return
        for j in range(bs):
            while True:
                try: I, o, _ = sample(b); t = target(o); break
                except Exception as e: print('skipped', repr(e), flush=True)
            vs[k][0][j, 0] = I * 255
            vs[k][1][j] = np.round(t[0] * 255); vs[k][2][j] = t[1]; vs[k][3][j] = t[2]
        ready.put(k)

class Feed:
    """Light helpers fill shared batches."""
    def __init__(s, bs, workers=10, slots=24, seed=1):
        size = sum(int(np.prod(sh)) * np.dtype(ty).itemsize for _, sh, ty in SHAPES) * bs
        s.mem = [shared_memory.SharedMemory(create=True, size=size) for _ in range(slots)]; s.v = [views(m.buf, bs)[0] for m in s.mem]
        s.free, s.ready = Queue(), Queue()
        for k in range(slots): s.free.put(k)
        s.ps = [Process(target=work, args=([m.name for m in s.mem], bs, s.free, s.ready, seed * 1000 + i), daemon=True) for i in range(workers)]
        for p in s.ps: p.start()
    def next(s, put):
        k = s.ready.get(timeout=300); out = [put(v) for v in s.v[k]]; s.free.put(k); return out
    def stop(s):
        for p in s.ps: p.terminate()
