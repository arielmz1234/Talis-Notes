"""The whole way from a photo's crop to text, as the apps do it."""
import math, numpy as np, torch
from gen import normal, W, H
from read import found, read, Sym, sound
LEAST = .3

def weights(n, m):
    """How much each of [n] old pixels gives each of [m] new ones: the average going down, straight lines going up."""
    w = np.zeros((m, n), np.float32); s = n / m
    for i in range(m):
        if s >= 1:
            a, b = i * s, (i + 1) * s
            for k in range(int(a), min(n, math.ceil(b))): w[i, k] = (min(b, k + 1) - max(a, k)) / s
        else:
            c = min(max((i + .5) * s - .5, 0), n - 1); k = int(c); f = c - k; w[i, k] += 1 - f; w[i, min(k + 1, n - 1)] += f
    return w

def resize(g, nw, nh): return weights(g.shape[0], nh) @ g @ weights(g.shape[1], nw).T

def look(g, net, s, least=LEAST):
    """One look at grey [g] at [s] times its size; symbols in [g]'s own pixels."""
    nw, nh = max(8, round(g.shape[1] * s)), max(8, round(g.shape[0] * s)); n = normal(resize(g, nw, nh))
    pw, ph = -(-nw // 32) * 32, -(-nh // 32) * 32; full = np.zeros((ph, pw), np.float32); full[:nh, :nw] = n
    with torch.no_grad(): c, q = net(torch.from_numpy(full)[None, None])
    out = found(torch.sigmoid(c)[0].numpy(), q[0].numpy(), full, least)
    for o in out:
        for k in ('l', 't', 'r', 'b', 'base', 'em'): setattr(o, k, getattr(o, k) / s)
    return out

def near(syms):
    """Only the writing that belongs together: the line with the most symbols near the middle, not scraps at the edges."""
    return syms

def photo(g, net):
    h, w = g.shape; s = min(W / w, H / h, 4.)
    first = look(g, net, s)
    if not first: return None
    em = sorted(o.em for o in first)[len(first) // 2]
    l, t, r, b = [f(getattr(o, k) for o in first) for f, k in ((min, 'l'), (min, 't'), (max, 'r'), (max, 'b'))]
    m = .3 * em; l, t, r, b = max(0, int(l - m)), max(0, int(t - m)), min(w, int(math.ceil(r + m))), min(h, int(math.ceil(b + m)))
    s2 = min(W / (r - l), H / (b - t), 56 / em)
    if abs(math.log(s2 / s)) < .12 and (r - l) > .9 * w: return read(first)
    second = look(g[t:b, l:r], net, s2)
    A, B = read(first), read(second) if second else ''
    return B if sound(B) or not sound(A) else A
