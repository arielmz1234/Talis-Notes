"""Photos with what they say, for the apps' own code: count, then width, height, text length, text, grey bytes."""
import sys, struct, random, numpy as np, torch, gen
from gen import *
from read import truth, sound
from pipe import photo
from net import Net
import export
def main(pt, n, dst, seed=77):
    net = export.main(pt, dst + '.net'); random.seed(seed); np.random.seed(seed); b = Bank('test'); out = [struct.pack('<i', n)]; good = 0
    for i in range(n):
        while True:
            I, o, row = sample(b); t = truth(row)
            if sound(t): break
        g = np.clip(gen.RAW[0], 0, 255).astype(np.uint8); u = t.encode(); out.append(struct.pack('<3i', g.shape[1], g.shape[0], len(u)) + u + g.tobytes())
        good += photo(g.astype(np.float32), net) == t
    open(dst, 'wb').write(b''.join(out)); print('python right', good, 'of', n)
if __name__ == '__main__': main(sys.argv[1], int(sys.argv[2]), sys.argv[3])
