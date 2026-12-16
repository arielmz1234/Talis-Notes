"""The weights as one small file: every layer in the order it runs, a signed byte per weight and a scale per row."""
import sys, struct, numpy as np, torch, torch.nn as nn
from net import *
def fused(seq):
    c = seq[0]; w = c.weight.detach().double().numpy().copy(); b = np.zeros(w.shape[0]) if c.bias is None else c.bias.detach().double().numpy().copy()
    if len(seq) > 1 and isinstance(seq[1], nn.BatchNorm2d):
        n = seq[1]; k = (n.weight / torch.sqrt(n.running_var + n.eps)).detach().double().numpy(); w *= k[:, None, None, None]; b = b * k + (n.bias - n.running_mean * n.weight / torch.sqrt(n.running_var + n.eps)).detach().double().numpy()
    return w, b
def layers(n):
    def blk(m): return [m.dw, m.p1] + ([m.p2] if isinstance(m, Block) else [])
    L = [n.stem[0], n.stem[1]]
    for i in range(4):
        if i: L += [nn.Sequential(n.down[i-1][0], n.down[i-1][1]), n.down[i-1][2]]
        for m in n.body[i]: L += blk(m)
    L += [n.lat[3]]
    for i in (2, 1, 0): L += [n.lat[i]] + blk(n.up[i])
    L += blk(n.last) + [n.cls[0], nn.Sequential(n.cls[1]), n.geo[0], nn.Sequential(n.geo[1])]
    return L
def main(src, dst):
    n = Net().eval(); n.load_state_dict(torch.load(src, map_location='cpu')); out = [b'TFR1']; L = layers(n); out.append(struct.pack('<i', len(L)))
    for s in L:
        w, b = fused(s); c = s[0]; o = w.shape[0]; scale = np.abs(w).reshape(o, -1).max(1) / 127; scale[scale == 0] = 1
        q = np.clip(np.round(w / scale[:, None, None, None]), -127, 127).astype(np.int8)
        out.append(struct.pack('<5i', o, w.shape[1], w.shape[2], c.stride[0], c.groups)); out.append(scale.astype('<f4').tobytes()); out.append(b.astype('<f4').tobytes()); out.append(q.tobytes())
        # the same rounding put back, so it can be tested here too
        c.weight.data = torch.from_numpy((q * scale[:, None, None, None]).astype(np.float32)); c.bias = nn.Parameter(torch.from_numpy(b.astype(np.float32)))
        if len(s) > 1 and isinstance(s[1], nn.BatchNorm2d): m = s[1]; m.weight.data.fill_(1); m.bias.data.zero_(); m.running_mean.zero_(); m.running_var.fill_(1); m.eps = 0
    open(dst, 'wb').write(b''.join(out)); print(len(L), 'layers', sum(map(len, out)) // 1024, 'KB'); return n
if __name__ == '__main__': main(*sys.argv[1:])
