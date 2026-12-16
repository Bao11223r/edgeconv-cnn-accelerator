# Cycle-accurate Python model of the EdgeConv RTL (line buffer, 6-stage pipeline,
# credit flow control, FIFO, max-pool). Compares against cnn_golden.py with random
# sizes / back-pressure. Used to sanity-check the micro-architecture before RTL sim.
import random, sys
import os; sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from cnn_golden import run as golden
PIPE_LAT=6; FIFO_DEPTH=16; MAX_W=128

def sim(w,h,kern,bias,shift,pool,ready_pct,idle_pct,seed):
    rnd=random.Random(seed)
    img=[rnd.randint(0,255) for _ in range(w*h)]
    exp=golden(img,w,h,kern,bias,shift,pool)
    # ctrl
    ow,oh=w-2,h-2
    exp_out=(ow//2)*(oh//2) if pool else ow*oh
    tot_in=w*h; run=True; in_cnt=push_cnt=out_cnt=0
    # linebuf
    col=row=0; lb0=[0]*MAX_W; lb1=[0]*MAX_W
    top=[0,0,0]; mid=[0,0,0]; bot=[0,0,0]; wv=0; wr=wc=0
    v1=0; prod=[0]*9; r1=c1=0; v2=0; ps=[0]*3; r2=c2=0; av=0; acc=0; ar=ac=0
    qv=0; qp=0; qr=qc=0; hold=0; rowbuf=[0]*(MAX_W//2); pv=0; pp=0
    fifo=[]; outs=[]
    sv=0; sidx=0; gap=0; cyc=0
    while True:
        cyc+=1
        if cyc>200000: return "TIMEOUT"
        # TB source: decide drive for this cycle
        if sv==0 and sidx<tot_in:
            if gap>0: gap-=1
            else: sv=1
        sdata=img[sidx] if sv else 0; slast=(sidx==tot_in-1)
        ready=rnd.randrange(100)<ready_pct
        # comb
        s_tready= run and in_cnt!=tot_in and len(fifo)<FIFO_DEPTH-PIPE_LAT
        s_fire= sv and s_tready
        m_tvalid=len(fifo)>0; m_fire=m_tvalid and ready
        push=pv; push_last=(push_cnt==exp_out-1)
        done= run and in_cnt==tot_in and out_cnt==exp_out
        if s_fire and (slast!=(in_cnt==tot_in-1)): return "ERR_TLAST"
        # pool comb
        idx=(qc>>1); pair=max(hold,qp); quad=max(rowbuf[idx],pair)
        # ---- seq updates (use old values) ----
        if push and len(fifo)>=FIFO_DEPTH: return "OVERFLOW"
        if m_fire: outs.append(fifo.pop(0))
        if push:
            fifo.append((pp,push_last))
        n_pv = (qv and (qr&1) and (qc&1)) if pool else qv
        n_pp = pp
        if pool and qv and (qr&1) and (qc&1): n_pp=quad
        if not pool and qv: n_pp=qp
        if qv and not (qc&1): hold_n=qp
        else: hold_n=hold
        if qv and (qc&1) and not (qr&1): rowbuf[idx]=pair
        hold=hold_n; pv,pp=n_pv,n_pp
        # quant
        n_qv=av
        if av:
            v=0 if acc<0 else min(acc>>shift,255); qp,qr,qc=v,ar,ac
        qv=n_qv
        # mac stage3
        n_av=v2
        if v2: acc=ps[0]+ps[1]+ps[2]+bias; ar,ac=r2,c2
        av=n_av
        n_v2=v1
        if v1: ps=[prod[0]+prod[1]+prod[2],prod[3]+prod[4]+prod[5],prod[6]+prod[7]+prod[8]]; r2,c2=r1,c1
        v2=n_v2
        win=top+mid+bot
        n_v1=wv
        if wv: prod=[win[i]*kern[i] for i in range(9)]; r1,c1=wr,wc
        v1=n_v1
        # linebuf
        t2=lb1[col]; t1=lb0[col]
        n_wv= s_fire and col>=2 and row>=2
        if s_fire:
            top=[top[1],top[2],t2]; mid=[mid[1],mid[2],t1]; bot=[bot[1],bot[2],sdata]
            wr,wc=row-2,col-2
            lb1[col]=t1; lb0[col]=sdata
            if col==w-1: col=0; row+=1
            else: col+=1
        wv=n_wv
        # ctrl counters
        if s_fire: in_cnt+=1
        if push: push_cnt+=1
        if m_fire: out_cnt+=1
        if done: run=False
        # src handshake
        if s_fire:
            sidx+=1; sv=0
            if rnd.randrange(100)<idle_pct: gap=rnd.randint(1,3)
            if sidx<tot_in and gap==0: sv=1
        if not run and not fifo:
            if sidx!=tot_in: return "INPUT NOT FULLY ACCEPTED"
            break
    data=[d for d,l in outs]; lasts=[l for d,l in outs]
    if data!=exp: return f"DATA MISMATCH {len(data)} vs {len(exp)}"
    if lasts!=[False]*(len(exp)-1)+[True]: return "TLAST WRONG"
    return "OK"

random.seed(1); bad=0; n=0
cases=[(3,3,0),(4,4,1),(128,3,0),(3,20,0),(10,10,1),(11,10,1),(10,11,1),(11,11,1),(128,10,1),(8,8,0)]
for i in range(60):
    w=random.randint(3,128); h=random.randint(3,30); p=random.randint(0,1)
    if p and (w<4 or h<4): p=0
    cases.append((w,h,p))
for (w,h,p) in cases:
    k=[random.randint(-128,127) for _ in range(9)]
    for rp,ip in [(100,0),(50,20),(10,60),(80,0)]:
        res=sim(w,h,k,random.randint(-32768,32767),random.randint(0,12),p,rp,ip,random.randint(0,1<<30))
        n+=1
        if res!="OK": bad+=1; print(w,h,p,rp,ip,res)
print("runs",n,"fail",bad)
sys.exit(1 if bad else 0)
