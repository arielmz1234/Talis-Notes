"""A few varied cases both apps' tests read: few.py <weights> <out.cases> <seed>"""
import sys, struct, random, numpy as np, gen, export
from gen import *
from read import truth, sound
from pipe import photo
pt,dst,seed=sys.argv[1],sys.argv[2],int(sys.argv[3])
net=export.main(pt,dst+'.net'); random.seed(seed); np.random.seed(seed); b=Bank('test'); out=[]
want=[lambda t:'\\f' in t and '^' in t,lambda t:'\\r' in t,lambda t:'sin' in t,lambda t:'ln' in t,lambda t:'\\a' in t,lambda t:',' in t,lambda t:'log' in t or '\\l' in t,lambda t:'e^' in t]+[lambda t:6<len(t)<30]*6
while want:
    I,o,row=sample(b); t=truth(row)
    g=np.clip(gen.RAW[0],0,255).astype(np.uint8)
    if not sound(t) or len(t)>34 or len(t)<4 or g.size>90000: continue
    k=next((k for k,f in enumerate(want) if f(t)),None)
    if k is None or photo(g.astype(np.float32),net)!=t: continue
    want.pop(k); t=t.replace('g(x)=','f(x)=').replace('h(x)=','f(x)='); u=t.encode(); out.append(struct.pack('<3i',g.shape[1],g.shape[0],len(u))+u+g.tobytes()); print(t)
open(dst,'wb').write(struct.pack('<i',len(out))+b''.join(out))
