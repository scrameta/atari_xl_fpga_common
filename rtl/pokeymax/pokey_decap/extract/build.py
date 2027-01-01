"""Writes pokey_decap_sheet1-5.vhdl. The gates come from the netlist, the cell instances from the text below.
usage: build.py output_directory (reads nl2-7.txt from the current directory)"""
import re,gen,sys
OUT=sys.argv[1]
# --- sheet 1 automatic names -------------------------------------------------
L=open('nl2.txt').read()
R=gen.REN[2]
for a,y in re.findall(r'IN=(n\d+).*? R\d+:Q=Addr(\w)w',L):
    R[a]='selW_'+y; R[re.search(r'PASS (n\d+) <-> '+a+' ',L)[1]]='rowW_'+y
for a,b in re.findall(r'\) Addr(\w)r = INV\[-\]\((n\d+)\)',L):
    R[b]='nRowR_'+a; R[re.search(re.escape(b)+r' = INV\[-\]\((n\d+)\)',L)[1]]='rowR_'+a
for p,m,l,k in (('n352','n350','n358',3),('n335','n333','n341',2),('n318','n316','n324',1),('n301','n299','n307',0)):
    R[p]=f'A({k})';R[m]=f'aMid{k}';R[l]=f'aLat{k}'
gen.REN[3]['n228']=gen.REN[6]['n417']=gen.REN[6]['n533']=gen.REN[6]['n266']='VSS'
H='''---------------------------------------------------------------------------
-- POKEY reference model, schematic sheet %d: %s
-- Simulation only. Logic from "ATARI Pokey reconstructed schematics" v1.3 by
-- Jorge Cwik (ijor).
--
-- Made by extract/build.py from the vector data of the PDF (page %d): do not edit.
-- "@(x,y)" is where the gate is drawn, in PDF points on a page of %s.
-- A net without a name on the schematic is n_x_y after the gate that drives it,
-- or has a name from extract/gen.py.
---------------------------------------------------------------------------
LIBRARY ieee;
USE ieee.std_logic_1164.all;
use work.pokey_decap_pkg.all;

'''
def sheet(pg,title,size,inp,outp,vec,cells,init=(),over=lambda o:o,inout=''):
    out,decl,used,_=gen.gen(pg); out=over(out); s=pg-1
    name=f'pokey_decap_sheet{s}'
    ports=[]; known=set()
    def add(lst,mode,d):
        for w in lst.split():
            n,_,v=w.partition(':'); t='std_logic' if not v else f'std_logic_vector({int(v)-1} downto 0)'
            i='' if not d else (" := '0'" if not v else " := (others => '0')")
            ports.append(f'{n} : {mode} {t}{i}'); known.add(n.lower())
    add(inp,'in',0);add(outp,'out',1);add(inout,'inout',0)
    sig=[]
    for w in vec.split():
        n,_,v=w.partition(':'); known.add(n.lower()); sig.append(f"  signal {n} : std_logic_vector({int(v)-1} downto 0) := (others => '0');")
    body='\n'.join(out)
    txt=re.sub(r'--.*','',body+'\n'+cells)
    txt=re.sub(r"'.'|\b\d+ ns\b",'',txt)
    ids=[]
    kw=set('''not or and xor after tg dyn_not pass mux2 mux3 work entity port map generic open for in to generate end if others begin downto
      pull_low to_x01 signal std_logic b i1 i2 i3 m ns process is when else true false option1 i b p c process'''.split())
    for m in re.finditer(r'\b([A-Za-z]\w*)\b(?!\s*=>)(?!\s*:\s)',txt):
        w=m[1]
        if w.lower() in kw or w.lower() in known or w.startswith(('cell_','s01','s02')): continue
        known.add(w.lower()); ids.append(w)
    ids=[w for w in ids if not w.startswith('work')]
    sc=sorted(ids,key=str.lower)
    for w in sc: sig.append(f"  signal {w} : std_logic := '{1 if w in init else 0}';")
    t=H%(s,title,pg,size)+f'entity {name} is\n  port (\n    '+';\n    '.join(ports)+f'\n  );\nend entity;\n\narchitecture decap of {name} is\n'+'\n'.join(sig)+'\nbegin\n'+body+'\n\n  -- numbered cells, and what the script leaves to hand\n'+cells.strip('\n')+'\nend architecture;\n'
    if 'UNRES' in t: print('UNRESOLVED in',pg,set(re.findall(r'UNRES\w+',t)))
    open(f'{OUT}/{name}.vhdl','w').write(t)
    print(name,len(sc),'signals')
drop=lambda *p: lambda o:[l for l in o if not any(q in l for q in p)]
# ---------------------------------------------------------------- sheet 1
c='''  -- data pads. Writes: the circle on Phi2B is a pass transistor (there is no
  -- pull-up on that line). Reads: cell 7 drives the pad while oeb is low.
  data : for b in 0 to 7 generate
    signal i1, i2, i3, m : std_logic := '0';
  begin
    i1 <= not to_x01(D(b)) after TG;
    i2 <= not i1 after TG;
    i3 <= not i2 after TG;
    pass(Phi2B, i3, m);
    Dw(b) <= not m after TG;
    D(b) <= 'Z' after TG when oeb = '1' else Dr(b) after TG;
  end generate;

'''
c+="  -- write address drivers\n"
for y in 'FEDBA9876543210':
    opt=' generic map (OPTION1 => true)' if y in 'F8' else ''
    nq='open' if y in 'BA9' else f'nAddrW({int(y,16)})'
    c+=f"  w{y} : entity work.cell_22{opt} port map (in_i => selW_{y}, c => Phi2B, q => AddrW({int(y,16)}), nq => {nq});\n"
def o2(o):
    r=[]
    for l in o:
        l=l.replace('not RW after','not to_x01(RW) after').replace('not CS0 after','not to_x01(CS0) after').replace('not CS1 after','not to_x01(CS1) after')
        l=re.sub(r'pass\(PreS01, (A\(\d\))',r'pass(PreS01, to_x01(\1)',l)
        l=re.sub(r'\bAddr(\w)r\b',lambda m:f'AddrR({int(m[1],16)})',l)
        r.append(l)
    return r
gen.REN[2]['n752']='oeb'; gen.REN[2]['n285']='n_876_2405'
sheet(2,'data bus, address decoder','2000 x 3000','Phi2B PreS01 RW CS0 CS1 A:4 Dr:8','Dw:8 AddrR:16 AddrW:16 nAddrW:16','',c,(),o2,'D:8')
# ---------------------------------------------------------------- common bus naming
def bus(t):
    t=re.sub(r'\bn?Addr(\w)w\b',lambda m:('nAddrW' if m[0][0]=='n' else 'AddrW')+f'({int(m[1],16)})',t)
    t=re.sub(r'\bAddr(\w)r\b',lambda m:f'AddrR({int(m[1],16)})',t)
    t=re.sub(r'\bSkctls_(\d)\b',r'Skctls(\1)',t)
    return t
# ---------------------------------------------------------------- sheet 2
c='''  cpad : for i in 0 to 5 generate K(i) <= kPad(i); end generate;
  IRQ <= pull_low(irqPull);

'''
c+="  -- keyboard scan counter, compare latch and KBCODE\n"
T=['kbT1','t2','t3','t4','t5','t6','t7'];NT=['nKbT1']+['n'+t for t in T[1:]]
for i in range(6):
    a,b=('s02','s01') if i%2==0 else ('s01','s02')
    nq=f'nKbCnt{i}' if i>3 else 'open'
    c+=f"  cnt{i} : entity work.cell_3_6 port map (pa => {a}, pb => {b}, r => kbScanDis, t => {T[i]}, nt => {NT[i]}, q => kbCnt{i}, nq => {nq}, tnext => {T[i+1]}, ntnext => {NT[i+1]});  -- cell {3 if i%2==0 else 6}\n"
for i in range(6): c+=f"  cmp{i} : entity work.cell_4 port map (d => kbCnt{i}, ld => kbCmpLd, nld => nKbCmpLd, q => kbCmp({i}), mismatch => kbDiff({i}));\n"
c+="  kbMatch <= not (kbDiff(0) or kbDiff(1) or kbDiff(2) or kbDiff(3) or kbDiff(4) or kbDiff(5)) after TG;\n"
c+="  kbCmp(6) <= kShift;\n  kbCmp(7) <= kCtrl;\n"
c+="  kbcode : for b in 0 to 7 generate\n    r : entity work.cell_1 port map (d => kbCmp(b), ld => kbcodeLd, nld => nKbcodeLd, rd => AddrR(9), q => Dr(b));\n  end generate;\n"
c+='''  ctrlLat  : entity work.cell_2 port map (s01 => s01, s02 => s02, d => iKR2, ld => kbSelCtrl, nld => nKbSelCtrl, q => kCtrl);
  shiftLat : entity work.cell_2 port map (s01 => s01, s02 => s02, d => iKR2, ld => kbSelShift, nld => nKbSelShift, q => kShift);

  -- keyboard control PLA (sheet of cells)
  keyQ1ff : entity work.cell_2 port map (s01 => s01, s02 => s02, d => keyD1, ld => nKeybClk, nld => keybClk, p => kbScanDis, q => keyQ1);
  keyQ0ff : entity work.cell_2 port map (s01 => s01, s02 => s02, d => keyD0, ld => nKeybClk, nld => keybClk, p => kbScanDis, q => keyQ0);
'''
def pla(pre,rows,outs):
    t='';col={o:[] for o in outs}
    for i,(a,b) in enumerate(rows):
        t+=f"  {pre}({i}) <= not ({' or '.join(a.split())}) after TG;\n".replace('/','not ')
        for o in b.split(): col[o].append(f'{pre}({i})')
    for o,r in col.items(): t+=f"  {o} <= not ({' or '.join(r)}) after TG;\n" if len(r)>1 else f"  {o} <= not {r[0]} after TG;\n"
    return t
def plarows(rows):
    """rows of the PLA straight from the circles on PDF page 7"""
    import collections
    inv=dict(re.findall(r'\) (\S+) = INV\[-\]\((iKR1|keyQ0|keyQ1|debComp|sdiStopBit|sdinStartBit|sdiQ1|sdoQ1|ssoEmpty)\)',open('nl7.txt').read()))
    d=collections.OrderedDict()
    for x,r,v in re.findall(r'\((\d+),\d+\) CROSS h=(n\d+) v=(\S+)',open('nl7.txt').read()): d.setdefault(r,[]).append((int(x),v))
    res=[]
    for r in rows:
        i=[];o=[]
        for x,v in sorted(set(d[r])):
            if v in inv: i.append('/'+inv[v])
            elif v in ('keyD0','keyD1','nLdComp','nLdKbus','sdoD1','sdonShftEn','preSdoLoad','nFramerr','sdiCompl','sd1D1','preSdiSet','noSdiErr'): o.append(v)
            else: i.append(v)
        res.append((' '.join(i),' '.join(o)))
    print(res); return res
c+=pla('kbRow',plarows('n176 n180 n184 n188 n192 n196 n200 n204'.split()),['keyD0','keyD1','nLdComp','nLdKbus'])
c+="\n  -- IRQEN, IRQST\n  irq_regs : for b in 0 to 7 generate\n    en : entity work.cell_5_12 port map (d => Dw(b), ld => AddrW(14), nld => nAddrW(14), nq => nIrqen(b));  -- cell 12\n    st : entity work.cell_9 port map (in_i => nIrqst(b), rd => AddrR(14), nq => Dr(b));\n  end generate;\n"
c+="\n  -- SKCTL, SKSTAT (bit 0 has no driver)\n  skc : for b in 0 to 7 generate\n    r : entity work.cell_5_12 port map (d => Dw(b), ld => AddrW(15), nld => nAddrW(15), q => Skctls(b));  -- cell 5\n  end generate;\n"
for b,n in ((7,'skFrameErr'),(6,'skKeyOvrun'),(5,'skSdiOvrun'),(4,'siDelay'),(3,'kShift'),(2,'lkeyDown'),(1,'sdiBusy')):
    c+=f"  sks{b} : entity work.cell_9 port map (in_i => {n}, rd => AddrR(15), nq => Dr({b}));\n"
def o3(o):
    r=[]
    for l in o:
        if 'pass(irqPull' in l: continue
        l=bus(l);l=re.sub(r'\bnIrqst_(\d)',r'nIrqst(\1)',l);l=re.sub(r'\bnIrqen(\d)',r'nIrqen(\1)',l);l=re.sub(r'\bkPad(\d)',r'kPad(\1)',l)
        l=re.sub(r'not (KR\d) after',r'not to_x01(\1) after',l); r.append(l)
    return r
sheet(3,'keyboard, IRQ, SKCTL and SKSTAT','3200 x 1900','s01 s02 KR1 KR2 keybClk setSdiCompl setSdoCompl setFramerr sdoFinish siDelay sdiBusy Timer1 Timer2 Timer4 Dw:8 AddrR:16 AddrW:16 nAddrW:16','K:6 Skctls:8 Init','kPad:6 nIrqst:8 nIrqen:8 kbCmp:8 kbDiff:6 kbRow:8',c,(),o3,'Dr:8 IRQ')
# ---------------------------------------------------------------- sheet 3
c="  -- POT counter\n"
for i in range(8):
    cr,ncr=('potCR','nPotClk') if i==0 else ('potCarry4','nPotCarry4') if i==4 else (f'bor({i-1})',f'nbor({i-1})')
    c+=f"  cnt{i} : entity work.cell_23 port map (s01 => s01, s02 => s02, p => potPreset, cr => {cr}, ncr => {ncr}, q => potQ({i}), nq => nPotQ({i}), bor => bor({i}), nbor => nbor({i}));\n"
c+='''  -- POT0-7 (cells 1 and 8: bit p of ALLPOT is the load signal of pot p), pads
  pots : for p in 0 to 7 generate
    bits : for b in 0 to 7 generate
      plain : if b /= p generate
        r : entity work.cell_1 port map (d => nPotQ(b), ld => PotLd(p), nld => PotnLd(p), rd => AddrR(p), q => Dr(b));
      end generate;
      allpot : if b = p generate
        r : entity work.cell_1 port map (d => nPotQ(b), ld => PotLd(p), nld => PotnLd(p), rd => AddrR(p), rdk => AddrR(8), q => Dr(b));  -- cell 8
      end generate;
    end generate;
    lat : entity work.cell_26 port map (s01 => s01, s02 => s02, in_i => nPotPin(p), nq => nPotPinLat(p));
    PAD(p) <= pull_low(potDump);
  end generate;
'''
o4=lambda o:[re.sub(r'\bP\((\d)\)',r'to_x01(PAD(\1))',bus(l)) for l in o]
sheet(4,'POT inputs, 15 kHz and 64 kHz dividers','3200 x 1900','s01 s02 Init sel15Khz Skctls:8 AddrR:16 AddrW:16','audClock keybClk','potQ:8 nPotQ:8 bor:8 nbor:8 PotLd:8 PotnLd:8 nPotPin:8 nPotPinLat:8',c,('n_1622_1401',),o4,'Dr:8 PAD:8')
# ---------------------------------------------------------------- sheet 4
c="  -- AUDCTL\n"
for b,(k,n) in enumerate([('q','sel15Khz'),('nq','disHiFltr2'),('nq','disHiFltr1'),('q','ch4Bits16'),('q','ch2Bits16'),('q','enFastClk3'),('q','enFastClk1'),('q','sel9bitPoly')]):
    c+=f"  audctl{b} : entity work.cell_5_12 port map (d => Dw({b}), ld => AddrW(8), nld => nAddrW(8), {k} => {n});\n"
c+="\n  -- RANDOM\n  rnd : for b in 0 to 7 generate\n    r : entity work.cell_9 port map (in_i => rand(b), rd => AddrR(10), nq => Dr(b));\n  end generate;\n"
tap=['poly5Out','n_3346_784','n_3346_1287','n_3346_1791']
for n in range(1,5):
    a=2*(n-1)
    c+=f"\n  -- channel {n}: AUDF{n} with its counter, AUDC{n}, poly5 gate, DAC\n"
    for i in range(8):
        cr,ncr=(f'CR{n}',f'nCR{n}') if i==0 else (f'bor{n}({i-1})',f'nbor{n}({i-1})')
        typ='cell_20' if i in(0,4) else 'cell_24'+(' generic map (OPTION1 => true)' if i==7 else '')
        nb=f'nBorrow{n}' if i==7 else f'nbor{n}({i})'; bb='open' if i==7 else f'bor{n}({i})'
        c+=f"  c{n}b{i} : entity work.{typ} port map (s01 => s01, s02 => s02, d => Dw({i}), wr => AddrW({a}), nwr => nAddrW({a}), ld => cntr{n}Ld, cr => {cr}, ncr => {ncr}, bor => {bb}, nbor => {nb});\n"
    c+=f"  audc{n}lo : for b in 0 to 3 generate\n    r : entity work.cell_5_12 port map (d => Dw(b), ld => AddrW({a+1}), nld => nAddrW({a+1}), nq => nVol{n}(b));  -- cell 12\n  end generate;\n"
    for b in range(4,8): c+=f"  audc{n}b{b} : entity work.cell_5_12 port map (d => Dw({b}), ld => AddrW({a+1}), nld => nAddrW({a+1}), q => audc{n}_{b});\n"
    c+=f"  p5g{n} : entity work.cell_2 port map (s01 => s01, s02 => s02, d => {tap[n-1]}, ld => Timer{n}, nld => nTimer{n}, r => audc{n}_7, q => poly5Gate{n});\n"
    if n<3: c+=f"  hpf{n} : entity work.cell_2 port map (s01 => s01, s02 => s02, d => audOut{n}, ld => hpLd{n}, nld => nTimer{n+2}, p => disHiFltr{n}, q => hpQ{n});\n"
    c+=f"  dac{n} : entity work.cell_11 port map (nv0 => nVol{n}(0), nv1 => nVol{n}(1), nv2 => nVol{n}(2), nv3 => nVol{n}(3), vol_only => audc{n}_4, in_i => {'audMix' if n<3 else 'audOut'}{n}, on0 => AUD{n}(0), on1 => AUD{n}(1), on2 => AUD{n}(2), on3 => AUD{n}(3));\n"
o5=lambda o:[bus(l) for l in o]
sheet(5,'polynomial counters, timers and audio','5000 x 2500','s01 s02 Init audClock resyncTwoTones resyncSerClk Dw:8 AddrR:16 AddrW:16 nAddrW:16','sel15Khz Timer1 Timer2 Timer4 AUD1:4 AUD2:4 AUD3:4 AUD4:4','rand:8 '+' '.join(f'bor{n}:8 nbor{n}:8 nVol{n}:4' for n in range(1,5)),c,('n_2424_2234',),o5,'Dr:8')
# ---------------------------------------------------------------- sheet 5
c='''  SOD  <= pull_low(sodPull);
  BCLK <= pull_low(bclkPull);
  OCLK <= pull_low(oclkPull);

  -- serial input shift register and SERIN
  ssiStop : entity work.cell_15 port map (d => sidIn, sh => ssiShft, tr => ssiTransf, rec => ssiRec, q => ssiStopB);  -- cell 25
  ssi(8) <= ssiStopB;
  sin : for b in 0 to 7 generate
    sr : entity work.cell_15 port map (d => ssi(b+1), sh => ssiShft, tr => ssiTransf, rec => ssiRec, load => ssiSet, lin => '1', q => ssi(b));  -- cell 17
    r  : entity work.cell_1 port map (d => ssi(b), ld => sdiLoad, nld => nSdiLoad, rd => AddrR(13), q => Dr(b));
  end generate;
  ssiStart : entity work.cell_15 port map (d => ssi(0), sh => ssiShft, tr => ssiTransf, rec => ssiRec, load => ssiSet, lin => '1', q => ssiLast);  -- cell 17

  -- SEROUT and the serial output shift register
  sso8 : entity work.cell_15 port map (d => '0', sh => ssoShft, tr => ssoTransfer, rec => ssoRec, load => ssoLoad, lin => '1', q => sso(8));  -- cell 17
  sout : for b in 0 to 7 generate
    r  : entity work.cell_5_12 port map (d => Dw(b), ld => AddrW(13), nld => nAddrW(13), q => serout(b));
    sr : entity work.cell_15 port map (d => sso(b+1), sh => ssoShft, tr => ssoTransfer, rec => ssoRec, load => ssoLoad, lin => serout(b), q => sso(b));
  end generate;
  ssoStart : entity work.cell_15 port map (d => sso(0), sh => ssoShft, tr => ssoTransfer, rec => ssoRec, load => ssoLoad, lin => '0', q => ssoQ);  -- cell 16

  -- Two-tone: the 2 in the gate clocks the timers but not the data (X on the schematic)
  pass(s02, Timer1, twoTone1);
  pass(s02, Timer2, twoTone2);
  n_2497_934 <= not (twoTone2 or (twoTone1 and n_2327_1086)) after TG;

  -- bit clock dividers
  div4 : entity work.cell_2 port map (s01 => s01, s02 => s02, d => togdTmr4, ld => Timer4, nld => nTimer4, p => resyncSerClk, r => rstTmrDiv, q => t4Q);
  div2 : entity work.cell_2 port map (s01 => s01, s02 => s02, d => togldTmr2, ld => Timer2, nld => nTimer2, r => rstTmrDiv, q => t2Q);

  -- serial data in PLA (sheet of cells)
  sdiff : entity work.cell_2 port map (s01 => s01, s02 => s02, d => sd1D1, ld => sdiClkDly, nld => nSdiClkDly, p => Init, q => sdiQ1);
  sdiBusy <= not sdiQ1 after TG;
'''
c+=pla('sdiRow',plarows('n113 n117 n121 n125 n129'.split()),['nFramerr','sdiCompl','sd1D1','preSdiSet','noSdiErr'])
c+='''
  -- serial data out PLA (sheet of cells)
  sdoff : entity work.cell_2 port map (s01 => s01, s02 => s02, d => sdoD1, ld => sdoClock, nld => nSdoClock, p => Init, q => sdoQ1);
  sdoFinish <= not sdoQ1 after TG;
'''
c+=pla('sdoRow',plarows('n62 n66 n70'.split()),['sdoD1','sdonShftEn','preSdoLoad'])
def o6(o):
    r=[]
    for l in o:
        if 'VSS' in l or '@(2470,1018)' in l or '@(2497,934)' in l: continue
        r.append(re.sub(r'not (SID|BCLK) after',r'not to_x01(\1) after',bus(l)))
    return r
sheet(6,'serial port','4000 x 1950','s01 s02 Init SID Timer1 Timer2 Timer4 Skctls:8 Dw:8 AddrR:16 AddrW:16 nAddrW:16','setFramerr setSdiCompl setSdoCompl sdoFinish siDelay sdiBusy resyncSerClk resyncTwoTones','ssi:9 sso:9 serout:8 sdiRow:5 sdoRow:3',c,('n_815_1348','n_3058_1525'),o6,'Dr:8 SOD BCLK OCLK')
