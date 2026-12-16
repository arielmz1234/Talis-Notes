"""How often a whole function, in handwriting never trained on, comes out exactly right."""
import sys, random, math, numpy as np, torch, cv2, collections
from net import Net
from gen import *
from read import *
def main(path, n, seed=5, show=0, oracle=False, dev='cpu'):
    net = None if oracle else Net().eval()
    if net: net.load_state_dict(torch.load(path, map_location='cpu')); net.to(dev)
    random.seed(seed); np.random.seed(seed); bank = Bank('test'); good = 0; near = 0; ims = []; kinds = collections.Counter(); by = collections.Counter(); tot = collections.Counter(); seen = 0
    import gen
    for i in range(n):
        while True:
            I, o, row = sample(bank, None)
            t = truth(row)
            if sound(t): break
        if oracle: syms = [Sym(CLASSES[c], 1., [], *v) for c, *v in o]
        else:
            with torch.no_grad(): c, g = net(torch.from_numpy((I * 255).astype(np.uint8) / np.float32(255))[None, None].to(dev))
            syms = found(torch.sigmoid(c)[0].cpu().numpy(), g[0].cpu().numpy(), I)
        got = read(syms); ok = got == t; good += ok; k = min(count(row) // 5, 5); tot[k] += 1; by[k] += ok
        want = collections.Counter(CLASSES[c] for c, *_ in o); have = collections.Counter(s.c for s in syms); allin = want == have; seen += allin
        if not ok:
            kinds['symbols' if not allin else 'layout'] += 1
            if len(ims) < show:
                v = cv2.cvtColor((255 - I * 255).astype(np.uint8), cv2.COLOR_GRAY2BGR); v = np.vstack([v, np.full((20, W, 3), 255, np.uint8)])
                for s in syms: cv2.rectangle(v, (int(s.l), int(s.t)), (int(s.r), int(s.b)), (60, 60, 230), 1)
                A = lambda z: z.replace('−', '-').replace('π', 'pi').replace('×', '*').replace('·', '.').replace('÷', ':').replace('√', 'R').encode('ascii', 'replace').decode()
                cv2.putText(v, A(got)[:80], (4, 174), 0, .42, (0, 0, 200), 1, cv2.LINE_AA)
                ims.append(cv2.copyMakeBorder(v, 2, 2, 2, 2, cv2.BORDER_CONSTANT, value=(255, 200, 120)))
                print(('S ' if not allin else 'L '), 'want', t, '\n     got', got)
    print('right %.1f%%' % (100 * good / n), 'symbols all right %.1f%%' % (100 * seen / n), dict(kinds), 'by length', {f'{k*5}-{k*5+4}': '%d%% of %d' % (100 * by[k] / tot[k], tot[k]) for k in sorted(tot)})
    if ims:
        ims = ims[:len(ims) // 3 * 3]; cv2.imwrite('ev.png', np.vstack([np.hstack(ims[i:i+3]) for i in range(0, len(ims), 3)]))
if __name__ == '__main__': main(sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), int(sys.argv[4]), len(sys.argv) > 5 and sys.argv[5] == 'o')
