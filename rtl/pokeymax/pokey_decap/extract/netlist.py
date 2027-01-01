"""Prints the netlist of one page: gates, pass transistors, NOR array circles, cell pins.
usage: netlist.py page (reads p.pdf from the current directory)"""
from schem_trace import *
import re
def run(n):
    P=build(n);W=P.W
    ends=[(w[e],i) for i,w in enumerate(W) for e in (0,-1)]
    names=collections.defaultdict(collections.Counter)
    sig=re.compile(r'^[A-Za-z]\w*( ?[Pp]g?\.[\d,\.]+)?( KHZ)?$')
    for t,c,bx,d in P.text:
        if not sig.match(t) or t in('Q','D','Ld','Rd','In','IN','T','R','P','C','Cell','WR','CR','BOR','Sh','Tr','REC','SET','T1','T2','RdK','LOAD') or t.startswith('Cell'): continue
        best=None
        horiz=abs(d[0])>.5
        for i,w in enumerate(W):
            for a,b in zip(w,w[1:]):
                h=abs(a[1]-b[1])<1
                if h!=horiz: pen=6
                else: pen=0
                # dist from text centre, and along extents
                q=min(segd(p,a,b) for p in ((c,(bx[0]+2,c[1]),(bx[2]-2,c[1])) if horiz else (c,(c[0],bx[1]+2),(c[0],bx[3]-2))))+pen
                if best is None or q<best[0]: best=(q,i)
        if best and best[0]<16: names[P.f(best[1])][t.split(' ')[0]]+=1
        else: print('  unplaced label',t,[round(x) for x in c],best and round(best[0]))
    for r,c in names.items():
        if len(c)>1: print('  multi-name net',dict(c))
    dup=collections.defaultdict(list)
    for r,c in names.items(): dup[c.most_common(1)[0][0]].append(r)
    for k,v in dup.items():
        if len(v)>1: print('  DUP label',k,[tuple(round(z) for z in W[r][0]) for r in v])
    nm={}
    usedX=set()
    def name(r):
        if r is None: return '??'
        if r not in nm:
            nm[r]=names[r].most_common(1)[0][0] if r in names else 'n%d'%r
        return nm[r]
    N=lambda p,t=1.2:name(P.net(p,t))
    used=set()
    digits=[(t,c) for t,c,_,_ in P.text if t in '12']
    xo=[]
    def phase(x0,y0,x1,y1):
        r=[t for t,c in digits if x0<c[0]<x1 and y0<c[1]<y1]
        return '/'.join('p'+t for t in r) or '-'
    def bub(p):
        b=[b for b in P.bub if math.dist(b,p)<5]
        return b[0] if b else None
    out=[]
    for t in P.tri:
        # apex: vertex whose opposite side is the axis-aligned one
        for k in range(3):
            a=t[k];b,c=t[(k+1)%3],t[(k+2)%3]
            if min(abs(b[0]-c[0]),abs(b[1]-c[1]))<.5 and abs(math.dist(a,b)-math.dist(a,c))<1: break
        m=((b[0]+c[0])/2,(b[1]+c[1])/2); bb=bub(a)
        o=(2*bb[0]-a[0],2*bb[1]-a[1]) if bb else a
        xs=[q[0] for q in t];ys=[q[1] for q in t]
        ph=phase(min(xs),min(ys),max(xs),max(ys))
        sup=[name(P.f(i)) for e,i in ends if (segd(e,a,b)<1.5 or segd(e,a,c)<1.5) and math.dist(e,a)>4 and segd(e,b,c)>1.5]
        out.append((m,f"{N(o)} = {'INV' if bb else 'BUF'}[{ph}]({N(m)})"+(f"  super={sup}" if sup else ''),m))
    for kind,L in (('NOR',P.nor),('AND',P.and_)):
        for k,r,it,w in L:
            mids={'L':(r.x0,(r.y0+r.y1)/2),'R':(r.x1,(r.y0+r.y1)/2),'T':((r.x0+r.x1)/2,r.y0),'B':((r.x0+r.x1)/2,r.y1)}
            c=((r.x0+r.x1)/2,(r.y0+r.y1)/2);s=None
            for q,mm in mids.items():
                d=(mm[0]-c[0],mm[1]-c[1]);l=math.hypot(*d);pp=(mm[0]+d[0]/l*3.6,mm[1]+d[1]/l*3.6)
                b=bub(pp)
                if b: s=q;o=(mm[0]+d[0]/l*7.2,mm[1]+d[1]/l*7.2)
            inv=bool(s)
            if not s:
                # flat side is back: find side with single wire end at mid
                for q,mm in mids.items():
                    if any(near(e,mm,1.5) for e,i in ends) and not any(near(e,mids['LRTB']['LRTB'.index(q)] if 0 else mm,0) for e,i in ends): s=q;o=mm
            back={'L':'R','R':'L','T':'B','B':'T'}[s]
            x0,y0,x1,y1=r;D=12
            reg={'R':(x1-14,y0-1,x1+2,y1+1),'L':(x0-2,y0-1,x0+14,y1+1),'B':(x0-1,y1-14,x1+1,y1+2),'T':(x0-1,y0-2,x1+1,y0+14)}[back]
            arc=[a for a in P.arc if math.dist(((a[1].x0+a[1].x1)/2,(a[1].y0+a[1].y1)/2),mids[back])<14]
            if arc:
                e=12;reg=(reg[0]-(e if back=='L' else 0),reg[1]-(e if back=='T' else 0),reg[2]+(e if back=='R' else 0),reg[3]+(e if back=='B' else 0))
            ins=[]
            for e,i in ends:
                if reg[0]<=e[0]<=reg[2] and reg[1]<=e[1]<=reg[3]:
                    xs_=[z for z in P.X if math.dist(z,e)<17 and segd(z,*(W[i][:2] if W[i][0]==e else W[i][-2:]))<3]; x=bool(xs_); usedX.update(xs_)
                    if (e,i) not in ins: ins.append((e,i,x))
            lst=sorted({(name(P.f(i))+('!X' if x else '')) for e,i,x in ins})
            kk=('X'if arc else '')+('N' if inv else '')+('OR' if kind=='NOR' else 'AND')
            out.append((c,f"{N(o)} = {kk}[{phase(x0,y0,x1,y1)}]({', '.join(lst)})",c))
    for t in P.pts:
        m=t['g'];
        out.append((m,f"PASS {N(t['a'],2)} <-> {N(t['b'],2)}  gate={N(t['g'],2.5)}",m))
    for c in P.cross:
        o=sorted(P.on(c,1.0)); hv={}
        for i in o:
            for a,b in zip(W[i],W[i][1:]):
                if segd(c,a,b)<1: hv['h' if abs(a[1]-b[1])<1 else 'v']=name(P.f(i))
        out.append((c,f"CROSS h={hv.get('h')} v={hv.get('v')}",c))
    for v in P.vcc: 
        out.append((v,f"VCC {N(v,5)}",v))
    for b in P.box:
        x0,y0,x1,y1=b
        ins=[(t,c) for t,c,_,_ in P.text if x0<c[0]<x1 and y0<c[1]<y1]
        ti=' '.join(t for t,c in ins if t.startswith('Cell') or len(t)>6)
        pins=[]
        for e,i in ends:
            if x0-1.5<=e[0]<=x1+1.5 and y0-1.5<=e[1]<=y1+1.5 and not(x0+1.5<e[0]<x1-1.5 and y0+1.5<e[1]<y1-1.5):
                lab=sorted((math.dist(c,e),t) for t,c in ins if not t.startswith('Cell'))
                side='L' if abs(e[0]-x0)<1.6 else 'R' if abs(e[0]-x1)<1.6 else 'T' if abs(e[1]-y0)<1.6 else 'B'
                s=f"{side}{round(e[0] if side in 'TB' else e[1])}:{lab[0][1] if lab and lab[0][0]<30 else '?'}={name(P.f(i))}"
                if s not in pins: pins.append(s)
        if pins: out.append(((x0,y0),f"BOX {ti} "+' '.join(sorted(pins)),b))
    print('  unusedX',[tuple(round(q) for q in z) for z in P.X if z not in usedX])
    print('==== PAGE',n)
    for c,s,_ in sorted(out,key=lambda z:(round(z[0][0]/60),z[0][1])) : print(f"({c[0]:.0f},{c[1]:.0f}) {s}")
run(int(sys.argv[1]))
