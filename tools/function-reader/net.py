import torch, torch.nn as nn, torch.nn.functional as F
from gen import CLASSES
C = len(CLASSES)

def cb(i, o, k=1, s=1, g=1): return nn.Sequential(nn.Conv2d(i, o, k, s, k // 2, groups=g, bias=False), nn.BatchNorm2d(o), nn.ReLU(True))

class Block(nn.Module):
    """Depthwise then pointwise, added to what came in."""
    def __init__(s, c, k=5):
        super().__init__()
        s.dw = nn.Sequential(nn.Conv2d(c, c, k, 1, k // 2, groups=c, bias=False), nn.BatchNorm2d(c))
        s.p1 = cb(c, c * 2); s.p2 = nn.Sequential(nn.Conv2d(c * 2, c, 1, bias=False), nn.BatchNorm2d(c))
    def forward(s, x): return x + s.p2(s.p1(s.dw(x)))

class Thin(nn.Module):
    """Depthwise then one pointwise, for the big maps."""
    def __init__(s, c, k=5):
        super().__init__()
        s.dw = nn.Sequential(nn.Conv2d(c, c, k, 1, k // 2, groups=c, bias=False), nn.BatchNorm2d(c)); s.p1 = cb(c, c)
    def forward(s, x): return x + s.p1(s.dw(x))

class Net(nn.Module):
    """Strides 4, 8, 16, 32 and back to 4; [classes, l t r b, baseline, size] for every 4 pixels."""
    def __init__(s, w=(32, 64, 112, 160), n=(1, 3, 4, 3), d=64):
        super().__init__()
        s.stem = nn.Sequential(cb(1, 16, 3, 2), cb(16, w[0], 3, 2))
        s.down = nn.ModuleList([nn.Sequential(nn.Conv2d(w[i], w[i], 5, 2, 2, groups=w[i], bias=False), nn.BatchNorm2d(w[i]), cb(w[i], w[i + 1])) for i in range(3)])
        s.body = nn.ModuleList([nn.Sequential(*[(Block if i else Thin)(w[i]) for _ in range(n[i])]) for i in range(4)])
        s.lat = nn.ModuleList([cb(c, d) for c in w])
        s.up = nn.ModuleList([Thin(d), Block(d), Block(d)])
        s.last = Thin(d)
        s.cls = nn.Sequential(cb(d, 80), nn.Conv2d(80, C, 1)); s.geo = nn.Sequential(cb(d, 48), nn.Conv2d(48, 6, 1))
        nn.init.constant_(s.cls[1].bias, -5.)
    def forward(s, x):
        f = []; x = s.stem(x)
        for i in range(4):
            if i: x = s.down[i - 1](x)
            x = s.body[i](x); f.append(x)
        y = s.lat[3](f[3])
        for i in (2, 1, 0): y = s.up[i](F.interpolate(y, scale_factor=2, mode='nearest') + s.lat[i](f[i]))
        y = s.last(y)
        return s.cls(y), s.geo(y)
