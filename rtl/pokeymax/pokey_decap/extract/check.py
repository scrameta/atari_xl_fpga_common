"""Lists signals without a driver or without a load. usage: check.py directory_of_the_sheets"""
import re,sys,glob
for f in sorted(glob.glob(sys.argv[1]+'/pokey_decap_sheet?.vhdl')):
    t=re.sub(r'--.*','',open(f).read()); body=t.split('\nbegin\n',1)[1]
    sigs=re.findall(r'^  signal (\w+) :',t.split('\nbegin\n')[0],re.M)
    outs=re.findall(r'^    (\w+) : (?:out|inout)',t,re.M); ins=re.findall(r'^    (\w+) : in ',t,re.M)
    drv=set()
    for m in re.finditer(r'^\s*(?:\w+ : )?(\w+)(?:\([^)]*\))? <=',body,re.M): drv.add(m[1].lower())
    for m in re.finditer(r'(\w+)(?:\(\w+\))?\);\s*$',body,re.M): 
        if re.search(r'^\s*(dyn_not|pass|mux2)\(',body[body.rfind('\n',0,m.start())+1:m.end()]): drv.add(m[1].lower())
    for m in re.finditer(r'\b(?:q|nq|tnext|ntnext|bor|nbor|mismatch|on\d) => (\w+)',body): drv.add(m[1].lower())
    n=lambda s:len(re.findall(r'\b'+s+r'\b',body,re.I))
    print(f[-12:],'undriven',[s for s in sigs+outs if s.lower() not in drv],'single-use',[s for s in sigs if n(s)<2],'unused in',[s for s in ins if n(s)<1])
