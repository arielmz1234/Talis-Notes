import sys, time, math, copy, os

def main():
    import torch, torch.nn.functional as F
    from net import Net
    from data import Feed
    steps, bs, lr, name = int(sys.argv[1]), 32, float(sys.argv[2]), sys.argv[3]
    start = sys.argv[4] if len(sys.argv) > 4 else None
    torch.backends.cudnn.benchmark = True
    net = Net().cuda(); print('weights', sum(p.numel() for p in net.parameters()))
    if start: net.load_state_dict(torch.load(start))
    ema = copy.deepcopy(net).eval(); opt = torch.optim.AdamW(net.parameters(), lr, weight_decay=.01); sc = torch.amp.GradScaler('cuda')
    feed = Feed(bs, seed=int(time.time()) % 100000)
    t = time.time(); a = [0, 0]
    for i in range(steps):
        x, h, g, m = feed.next(lambda v: torch.from_numpy(v).cuda())
        for p in opt.param_groups: p['lr'] = lr * min(1, (i + 1) / 500) * (.5 + .5 * math.cos(math.pi * i / steps)) + 1e-6
        x = x.float() / 255; h = h.float() / 255
        with torch.amp.autocast('cuda'): c, q = net(x)
        c, q = c.float(), q.float(); n = m.sum().clamp(min=1)
        p = torch.sigmoid(c).clamp(1e-4, 1 - 1e-4); pos = (h > .995).float()
        lc = -(pos * (1 - p) ** 2 * torch.log(p) + (1 - pos) * (1 - h) ** 4 * p ** 2 * torch.log(1 - p)).sum() / n
        w = torch.tensor([1, 1, 1, 1, 2, 2.], device='cuda')[None, :, None, None]
        lg = (F.smooth_l1_loss(q, g, reduction='none', beta=.1) * w * m[:, None]).sum() / n
        opt.zero_grad(); sc.scale(lc + lg).backward(); sc.unscale_(opt); torch.nn.utils.clip_grad_norm_(net.parameters(), 10); sc.step(opt); sc.update()
        d = min(.9995, (i + 1) / (i + 20))
        with torch.no_grad():
            for u, v in zip(ema.state_dict().values(), net.state_dict().values()):
                if u.dtype.is_floating_point: u.lerp_(v, 1 - d)
                else: u.copy_(v)
        a[0] += lc.item(); a[1] += lg.item()
        if i % 100 == 99: print(i + 1, 'seen %.3f place %.3f' % (a[0] / 100, a[1] / 100), int(time.time() - t), 's', flush=True); a = [0, 0]
        if i % 2500 == 2499: torch.save(ema.state_dict(), name + '.tmp'); os.replace(name + '.tmp', name)
    torch.save(ema.state_dict(), name); feed.stop(); print('done')
if __name__ == '__main__': main()
