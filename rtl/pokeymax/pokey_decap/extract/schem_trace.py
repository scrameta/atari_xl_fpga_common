"""Turns the vector drawing of a schematic page into wires, nets and symbols (needs pymupdf)."""
import pymupdf as fitz,sys,math,collections
doc=fitz.open('p.pdf')
def near(a,b,t=1.2): return abs(a[0]-b[0])<t and abs(a[1]-b[1])<t
def segd(p,a,b):
    dx,dy=b[0]-a[0],b[1]-a[1];L=dx*dx+dy*dy
    t=0 if L==0 else max(0,min(1,((p[0]-a[0])*dx+(p[1]-a[1])*dy)/L))
    return math.hypot(p[0]-a[0]-t*dx,p[1]-a[1]-t*dy)
class Page: pass
def load(n):
    P=Page(); p=doc[n-1]
    P.tri=[];P.bub=[];P.nor=[];P.and_=[];P.arc=[];P.ptb=[];P.gline=[];P.cross=[];P.box=[];P.dot=[];P.wire=[];P.X=[];P.vcc=[];P.other=[]
    shorts=[]
    for g in p.get_drawings():
        it=g['items'];k=''.join(i[0][0] for i in it);r=g['rect'];c=((r.x0+r.x1)/2,(r.y0+r.y1)/2);w=max(r.width,r.height)
        if g['type']=='f':
            if w<4:P.dot.append(c)
            continue
        if k=='cccc':
            if g['type']=='fs': P.dot.append(c)
            elif 6.5<w<8:P.bub.append(c)
            elif 9.5<w<12.5:P.cross.append(c)
            elif w<6.5:P.vcc.append(c)
            else:P.other.append(('circ',c))
            continue
        if k=='r': 
            P.box.append((r.x0,r.y0,r.x1,r.y1)); continue
        if 'c' in k:
            (P.nor if k=='lcclc' else P.and_ if 'lccll' in k or k.count('c')==2 and k.count('l')>=2 else P.arc if k=='c' else P.other).append((k,r,it,g['width'])); continue
        pts=[(it[0][1].x,it[0][1].y)]+[(i[2].x,i[2].y) for i in it]
        ok=all(near((i[1].x,i[1].y),q,.3) for i,q in zip(it,pts))
        if not ok: P.other.append((k,pts))
        if g['width'] and g['width']>.9: P.X.append(c);continue
        if k=='lll' and near(pts[0],pts[-1],.5): P.tri.append(pts[:3]);continue
        if k=='llll' and near(pts[0],pts[-1],.5) : P.other.append(('closed',c));continue
        if k=='lll' and 7<min(r.width,r.height)<8 and 14<w<15.2: P.ptb.append((pts,c));continue
        P.wire.append(pts)
    P.text=[]
    for b in p.get_text('dict')['blocks']:
        for l in b.get('lines',[]):
            t=''.join(s['text'] for s in l['spans']).strip()
            x0,y0,x1,y1=l['bbox']
            if t:P.text.append((t,((x0+x1)/2,(y0+y1)/2),(x0,y0,x1,y1),l['dir']))
    # split multi-line; pass transistors: channel gate line & lead
    P.pts=[]
    used=set()
    for pts,c in P.ptb:
        a,b=pts[0],pts[3]; m1=((pts[1][0]+pts[2][0])/2,(pts[1][1]+pts[2][1])/2); ma=((a[0]+b[0])/2,(a[1]+b[1])/2)
        d=(m1[0]-ma[0],m1[1]-ma[1]);L=math.hypot(*d);d=(d[0]/L,d[1]/L)
        g=(m1[0]+3*d[0],m1[1]+3*d[1])
        gi=None
        for i,w in enumerate(P.wire):
            if len(w)==2 and 14<math.dist(*w)<16 and near(((w[0][0]+w[1][0])/2,(w[0][1]+w[1][1])/2),g,1): gi=i
        if gi is None: print('!! no gate line',n,pts)
        else: used.add(gi)
        P.pts.append(dict(a=a,b=b,g=g))
    P.wire=[w for i,w in enumerate(P.wire) if i not in used]
    return P
def build(n,verbose=True):
    P=load(n); W=P.wire; par=list(range(len(W)))
    def f(i):
        while par[i]!=i: par[i]=par[par[i]]; i=par[i]
        return i
    def u(i,j): par[f(i)]=f(j)
    bb=[(min(q[0] for q in w)-1.5,min(q[1] for q in w)-1.5,max(q[0] for q in w)+1.5,max(q[1] for q in w)+1.5) for w in W]
    def on(p,t=.9): return [i for i,w in enumerate(W) if bb[i][0]<=p[0]<=bb[i][2] and bb[i][1]<=p[1]<=bb[i][3] and any(segd(p,w[k],w[k+1])<t for k in range(len(w)-1))]
    for i,w in enumerate(W):
        for e in (w[0],w[-1]):
            for j in on(e,1.3):
                v=W[j]
                if i==j: continue
                if any(near(e,c,2.5) for c in P.cross):
                    # transistor crossing: only join collinear pieces
                    other=w[1] if e==w[0] else w[-2]
                    hw=abs(other[1]-e[1])<1
                    hv=[abs(a[1]-b[1])<1 for a,b in zip(v,v[1:]) if segd(e,a,b)<1.3]
                    if hw in hv and not (near(e,v[0]) or near(e,v[-1])): P.other.append(('odd',e))
                    if hw in hv: u(i,j)
                    continue
                if near(e,v[0]) or near(e,v[-1]): u(i,j)
                else:
                    if not any(near(e,d,2) for d in P.dot):
                        if any(k!=i and k!=j and (near(e,W[k][0],.6) or near(e,W[k][-1],.6)) for k in on(e,1.3)):
                            P.other.append(('skip',e)); continue
                        P.other.append(('T-nodot',e))
                    u(i,j)
    for d in P.dot:
        o=on(d,1.0)
        for j in o[1:]: u(o[0],j)
        if len(o)<1: P.other.append(('dot-nowire',d))
    def net(p,t=1.2):
        o=[i for i,w in enumerate(W) if near(p,w[0],t) or near(p,w[-1],t)] or on(p,t)
        return f(o[0]) if o else None
    P.net=net;P.f=f;P.W=W;P.on=on
    return P
if __name__=='__main__':
    for n in range(2,8):
        P=build(n)
        print(n,{k:len(getattr(P,k)) for k in 'tri bub nor and_ arc pts cross box dot wire X vcc'.split()},'nets',len({P.f(i) for i in range(len(P.W))}))
        for o in P.other:
            if o[0] in('skip','dot-nowire','odd') or n in(5,6) and o[0]=='T-nodot': print('   ',o)
