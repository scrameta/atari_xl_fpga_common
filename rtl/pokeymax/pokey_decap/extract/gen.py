"""Netlist text to VHDL statements. REN gives names to nets that the schematic leaves without one."""
import re,collections
CH={1:dict(a='n691 n640 n872 n753',t='n168 n178 n177 n796 n159',o='n862 n864 n865 n830 n1087'),
    2:dict(a='n1089 n670 n906 n760',t='n66 n72 n79 n814 n55',o='n933 n934 n935 n915 n813'),
    3:dict(a='n1091 n650 n946 n767',t='n279 n289 n288 n272 cntr3Ld',o='n969 n972 - - n1092'),
    4:dict(a='n1096 n660 n985 n774',t='n116 n122 n129 n1095 n105',o='n1003 n1006 - - n1097')}
REN={2:{'n752':'-','n707':'csWr_n','n266':'RW','n265':'CS0','n264':'CS1'},
 3:{'n278':'AddrAw','n335':'KR1','n507':'KR2','n23':'kbMatch','n474':'kbSelBreak','n54':'kbSelShift','n58':'kbSelCtrl','n224':'nIrqAny',
    'n421':'kbCnt0','n426':'kbCnt1','n422':'kbCnt2','n427':'kbCnt3','n423':'kbCnt4','n428':'kbCnt5','n424':'nKbCnt4','n425':'nKbCnt5',
    'n431':'kbT1','n66':'nKbT1','n28':'nKbCmpLd','n15':'nKbcodeLd','n420':'kCtrl','n404':'nKbSelCtrl','n396':'nKbSelShift','n482':'iKR2','n488':'nKeybClk',
    'n329':'skresPulse','n326':'skFrameErr','n314':'skKeyOvrun','n301':'skSdiOvrun','n223':'irqPull','n343':'kPad0','n367':'kPad1','n351':'kPad2','n375':'kPad3','n359':'kPad4','n383':'kPad5',
    'n167':'nIrqen7','n209':'nIrqen6','n191':'nIrqen5','n155':'nIrqen4','n180':'nIrqen3','n143':'nIrqen2','n131':'nIrqen1','n119':'nIrqen0','n476':'breakSample'},
 4:{'n208':'potEnd','n93':'potCarry4','n41':'nPotCarry4','n103':'potCR','n443':'potDump','n216':'potStopped','n418':'hsyncMatch','n328':'khz64Match','n430':'audClkSel','n433':'KHZ64',
    'n167':'potQ(0)','n168':'nPotQ(0)','n225':'potQ(1)','n226':'nPotQ(1)','n228':'potQ(2)','n229':'nPotQ(2)','n231':'potQ(3)','n232':'nPotQ(3)','n234':'nPotQ(4)','n236':'potQ(5)','n237':'nPotQ(5)','n239':'potQ(6)','n240':'nPotQ(6)','n242':'potQ(7)','n243':'nPotQ(7)',
    **{f'{a}':f'nPotPinLat({p})' for a,p in zip('n122 n128 n134 n140 n146 n152 n158 n164'.split(),'67452301')},
    **{f'{a}':f'nPotPin({p})' for a,p in zip('n538 n525 n512 n499 n486 n473 n460 n447'.split(),'67452301')},
    **{f'{a}':f'P({p})' for a,p in zip('n539 n526 n513 n500 n487 n474 n461 n448'.split(),'67452301')},
    **{f'Pot{p}Ld':f'PotLd({p})' for p in range(8)},**{f'Pot{p}nLd':f'PotnLd({p})' for p in range(8)}},
 5:{'n193':'Addr9w','n1079':'n1070','Timers':'resyncTimers','n144':'nCR1','n143':'CR1','n40':'nCR2','n38':'CR2','n254':'nCR3','n253':'CR3','n90':'nCR4','n89':'CR4',
    'n145':'cntr1Ld','n41':'cntr2Ld','n91':'cntr4Ld','n320':'clk2Sel','n85':'clk4Sel','n306':'reloadSel12','n296':'reloadSel34','n644':'noiseSel1','n674':'noiseSel2','n654':'noiseSel3','n664':'noiseSel4','n818':'hpLd1','n890':'hpLd2',
    **{a:f'rand({i})' for a,i in zip('n525 n512 n457 n515 n511 n513 n510 n26'.split(),'76543210')}},
 6:{'n554':'Skctls_5','n93':'nSdiLoad','n10':'nSdiLoad','n424':'BCLK','n499':'t4Q','n495':'t2Q','n488':'nTimer4','n492':'nTimer2','n505':'rstTmrDiv','n453':'bclkPull','n443':'serInClkSel','n556':'serOutClkA','n552':'serOutClkB','n532':'oclkPull','n283':'sodPull',
    'n24':'sidIn','n89':'ssiLast','n204':'nSdiClkDly','n80':'sdiClkDly','n578':'nSdoClock','n161':'ssoQ','n293':'sodSel','n313':'twoToneSel','n165':'ssoAllZero',
    **{a:f'sso({i})' for a,i in zip('n240 n239 n238 n237 n236 n235 n234 n233 sso_0'.split(),range(8,-1,-1))}}}
for c,d in CH.items():
    for k,nn in (('a',('audc%d_7','audc%d_6','audc%d_5','audc%d_4')),('t',('nBorrow%d','underflow%d','nUnderflow%d','nTimer%d','cntr%dLd')),('o',('nAudOut%d','audOut%d','audMix%d','hpQ%d','poly5Gate%d'))):
        for o,n in zip(d[k].split(),nn):
            if o!='-': REN[5][o]=n%c
LOW=lambda s:s
def gen(pg):
    L=open(f'nl{pg}.txt').read().split('\n'); R=REN[pg]
    gates=[];passes=[];cross=collections.defaultdict(dict);vcc=set()
    for l in L:
        m=re.match(r'\((\d+),(\d+)\) (\S+) = (\w+)\[(.*?)\]\((.*?)\)',l)
        if m: gates.append((int(m[1]),int(m[2]),m[3],m[4],m[5],m[6].split(', ')));continue
        m=re.match(r'\((\d+),(\d+)\) PASS (\S+) <-> (\S+)  gate=(\S+)',l)
        if m: passes.append((int(m[1]),int(m[2]),m[3],m[4],m[5]));continue
        m=re.match(r'\((\d+),(\d+)\) CROSS h=(\S+) v=(\S+)',l)
        if m: cross['h'+m[3]][m[4]]=1;cross['v'+m[4]][m[3]]=1; continue
        m=re.match(r'\((\d+),(\d+)\) VCC (\S+)',l)
        if m: vcc.add(m[3]);P0=0
    pos={}
    for x,y,o,*_ in gates: pos.setdefault(o,f'n_{x}_{y}')
    for v in vcc: pos.setdefault(v,None)
    used=set()
    def nm(n):
        r=R.get(n,n)
        if re.fullmatch(r'n\d+',r): r=R.get(r) or pos.get(r) or 'UNRESOLVED_'+r
        used.add(r); return r
    out=[];decl=[]
    gd={g[2] for g in gates}
    loads={i.replace('!X','') for g in gates for i in g[5]}|{q for p in passes for q in p[2:5]}|{h for v in cross.values() for h in v}
    kills=[]
    for x,y,o,k,ph,ins in gates:
        raw=[i for i in ins];c=f'  -- {k}{"" if ph=="-" else " "+ph} @({x},{y})'
        if pg==2 and (k=='BUF' or x<600): continue     # data bus pads: written by hand
        if re.fullmatch(r'n\d+',o) and o not in loads and o not in R: kills.append((x,y));continue  # superbuffer pull-up halves
        a=[nm(i) for i in raw if not i.endswith('!X')]; xs=[nm(i[:-2]) for i in raw if i.endswith('!X')]
        y_=nm(o)
        if pg==2 and re.fullmatch(r'Addr\wr',o): a.append('PreS01')
        op=' and ' if 'AND' in k else ' xor ' if k[0]=='X' else ' or '
        e=op.join(a); neg=k!='AND'
        if len(a)>1: e2='('+e+')'
        else: e2=e
        if ph=='-':
            assert not xs or 'AND' in k,(pg,x,y)
            if xs: e2='('+op.join(a+xs)+')' ;e=op.join(a+xs)
            out.append(f'  {y_} <= {"not "+e2 if neg else e} after TG;{c}')
        else:
            s='s0'+ph[1]
            assert k!='AND' and len(ph)==2
            if xs:
                m='l_'+re.sub(r'\W','_',y_).rstrip('_'); decl.append(m)
                out.append(f'  pass({s}, {e}, {m});{c}')
                out.append(f'  {y_} <= not ({" or ".join([m]+xs)}) after TG;')
            else: out.append(f'  dyn_not({s}, {e}, {y_});{c}')
    out.append('');out.append('  -- NOR arrays (depletion pull-up, one pull-down transistor per circle)')
    for v in sorted(vcc,key=lambda v:(nm(v) if 0 else v)):
        ins=cross.get('h'+v) or cross.get('v'+v)
        if not ins: continue
        out.append(f'  {nm(v)} <= not ({" or ".join(nm(i) for i in ins)}) after TG;')
    out.append('');out.append('  -- pass transistors')
    by=collections.defaultdict(list)
    for p in passes: by[p[2]].append(p);by[p[3]].append(p)
    done=set()
    for p in passes:
        if p in done: continue
        x,y,a,b,g=p
        if pg==2 and (x<600 or x>1890): continue
        tgt=None
        for n in (a,b):
            if len(by[n])==2 and n not in gd and all(nm(q[4])!=nm(g) or q==p for q in by[n]) and not nm(n).startswith(('togdTmr','togld','Timer','audClock')): tgt=n
        if tgt:
            q=[z for z in by[tgt] if z!=p][0]; done|={p,q}
            o1=[n for n in p[2:4] if n!=tgt][0];o2=[n for n in q[2:4] if n!=tgt][0]
            out.append(f'  mux2({nm(p[4])}, {nm(o1)}, {nm(q[4])}, {nm(o2)}, {nm(tgt)});  -- @({x},{y})')
        else: out.append(f'  pass({nm(g)}, {nm(a)}, {nm(b)});  -- @({x},{y})')
    return out,decl,used,kills
if __name__=='__main__':
    for pg in range(2,7):
        out,decl,used,k=gen(pg)
        open(f'out/g{pg}.txt','w').write('\n'.join(out)); print(pg,len(out),[u for u in used if 'UNRES' in u],'pulled-up halves',len(k))
