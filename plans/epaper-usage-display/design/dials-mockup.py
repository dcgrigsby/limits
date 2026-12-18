import math, sys
from PIL import Image, ImageDraw, ImageFont
S=4; W,H=400*S,300*S
DIN="/System/Library/Fonts/Supplemental/DIN Alternate Bold.ttf"; AV="/System/Library/Fonts/Avenir Next.ttc"
def din(px): return ImageFont.truetype(DIN,px*S)
def av(px,idx=2): return ImageFont.truetype(AV,px*S,index=idx)   # 5≈Demi Bold, 2≈Medium? pick below
# sample data (used %): Claude 5h 42 (2h 10m), Claude 7d 18 (Mon 9 AM), Codex 7d 65 (Mon 5:34 PM)
DATA=[("Claude",[("5h",58,"2h 10m"),("7d",82,"Mon 9 AM")]),("Codex",[("7d",35,"Mon 5:34 PM")])]   # percent LEFT
def ctext(d,xy,t,f,anchor="mm"): d.text(xy,t,font=f,fill=0,anchor=anchor)
def dial(d,cx,cy,r,pct,needle=True,sweep=240,ticks=True,label=None,big=None,sub=None,thick=None):
    a0=90+(360-sweep)/2; a1=a0+sweep            # PIL angles: 0=3 o'clock, clockwise
    t=thick or max(3,r//9)
    bb=[cx-r,cy-r,cx+r,cy+r]
    d.arc(bb,a0,a1,fill=0,width=S*2)                         # outer rim
    # red zone 80-100% as a solid band
    d.arc([cx-r+S*3,cy-r+S*3,cx+r-S*3,cy+r-S*3],a0,a0+sweep*0.2,fill=0,width=t)   # low-fuel band: 0-20% left
    if ticks:
        for i in range(0,101,10):
            a=math.radians(a0+sweep*i/100); L=r*(0.16 if i%50==0 else 0.09)
            x1,y1=cx+(r-S*3)*math.cos(a),cy+(r-S*3)*math.sin(a); x2,y2=cx+(r-S*3-L)*math.cos(a),cy+(r-S*3-L)*math.sin(a)
            d.line([x1,y1,x2,y2],fill=0,width=S*(3 if i%50==0 else 2))
    # needle
    if not needle:
        if label: ctext(d,(cx,cy+r*0.42),label[0],label[1])
        return
    a=math.radians(a0+sweep*min(max(pct,0),100)/100); nl=r*0.78; bw=r*0.07
    tip=(cx+nl*math.cos(a),cy+nl*math.sin(a)); p=a+math.pi/2
    d.polygon([tip,(cx+bw*math.cos(p),cy+bw*math.sin(p)),(cx-bw*math.cos(p),cy-bw*math.sin(p))],fill=0)
    d.ellipse([cx-bw*1.6,cy-bw*1.6,cx+bw*1.6,cy+bw*1.6],fill=0)
    if big: ctext(d,(cx,cy+r*0.66),big[0],big[1])
    if label: ctext(d,(cx,cy+r*0.42),label[0],label[1])
def finish(img,out):
    im=img.resize((400,300),Image.LANCZOS).point(lambda v:255 if v>140 else 0).convert('1'); im.save(out); return im
def header(d):
    d.rounded_rectangle([0,0,W-1,H-1],radius=14*S,fill=255,outline=0,width=S*3)
    d.rounded_rectangle([0,0,W-1,34*S],radius=14*S,fill=0); d.rectangle([0,20*S,W-1,34*S],fill=0)
    d.text((14*S,17*S),"LIMITS",font=av(18,0),fill=255,anchor="lm")
    d.text((386*S,17*S),"Updated 7:46 PM",font=av(13,5),fill=255,anchor="rm")
def card(d,x0,y0,x1,y1): d.rounded_rectangle([x0*S,y0*S,x1*S,y1*S],radius=12*S,outline=0,width=S*2)

# A: one big dial per provider, needle = tightest window
img=Image.new('L',(W,H),255); d=ImageDraw.Draw(img); header(d)
for i,(name,wins) in enumerate(DATA):
    card(d,8+196*i,42,196+196*i,292); cx=(102+196*i)*S; cy=132*S; r=74*S
    top=max(wins,key=lambda w:w[1])
    dial(d,cx,cy,r,top[1],label=(top[0],av(16,2)),big=(f"{top[1]}%",din(40)))
    ctext(d,(cx,228*S),name,av(20,2))
    ctext(d,(cx,252*S),f"resets {top[2]}",av(13,5))
    other=[w for w in wins if w is not top]
    if other: ctext(d,(cx,274*S),f"{other[0][0]} {other[0][1]}% · {other[0][2]}",av(13,5))
finish(img,sys.argv[1]+"/A-two-dials.png")

# B: a dial per window, grouped by provider
img=Image.new('L',(W,H),255); d=ImageDraw.Draw(img); header(d)
cols=[(n,w) for n,ws in DATA for w in ws]; n=len(cols); cw=400/n
prev=None
for i,(name,(lab,pct,reset)) in enumerate(cols):
    cx=(cw*i+cw/2)*S; cy=138*S; r=int(min(cw/2-14,58))*S
    dial(d,cx,cy,r,pct,label=(lab,av(13,5)),big=(f"{pct}%",din(30)))
    ctext(d,(cx,222*S),reset,av(12,5))
    if name!=prev:
        span=[j for j,c in enumerate(cols) if c[0]==name]; card(d,cw*span[0]+6,42,cw*(span[-1]+1)-6,292)
        span=[j for j,c in enumerate(cols) if c[0]==name]; x0=cw*span[0]*S; x1=cw*(span[-1]+1)*S
        ctext(d,((x0+x1)/2,266*S),name,av(20,2)); d.line([x0+18*S,243*S,x1-18*S,243*S],fill=0,width=S*2); prev=name
finish(img,sys.argv[1]+"/B-dial-per-window.png")

# C: three dials, no header, no resets
img=Image.new('L',(W,H),255); d=ImageDraw.Draw(img)
d.rounded_rectangle([0,0,W-1,H-1],radius=14*S,outline=0,width=S*3)
cols=[(n,w) for n,ws in DATA for w in ws]; n=len(cols); cw=(400-12)/n; prev=None
for i,(name,(lab,pct,reset)) in enumerate(cols):
    if name!=prev:
        span=[j for j,c in enumerate(cols) if c[0]==name]
        x0=6+cw*span[0]+4; x1=6+cw*(span[-1]+1)-4
        card(d,x0,10,x1,290); d.rounded_rectangle([x0*S,236*S,x1*S,290*S],radius=12*S,fill=0)
        d.rectangle([x0*S,236*S,x1*S,250*S],fill=0)
        d.text(((x0+x1)/2*S,263*S),name,font=av(24,2),fill=255,anchor="mm"); prev=name
    cx=(6+cw*i+cw/2)*S; cy=96*S; r=int(cw/2-9)*S
    dial(d,cx,cy,r,pct,label=(lab,av(17,2)))
    ctext(d,(cx,186*S),f"{pct}%",din(50))
finish(img,sys.argv[1]+"/C-three-dials.png")

# D: logos instead of names, no inner frames
L=sys.argv[1]+"/../logos/"
def logo(img,path,cx,cy,size):
    m=Image.open(L+path).convert("L"); m=m.resize((size*S,size*S),Image.LANCZOS)
    img.paste(0,(int(cx-size*S/2),int(cy-size*S/2)),m.point(lambda v:255-v))
img=Image.new('L',(W,H),255); d=ImageDraw.Draw(img)
d.rounded_rectangle([0,0,W-1,H-1],radius=14*S,outline=0,width=S*3)
cols=[(n,w) for n,ws in DATA for w in ws]; n=len(cols); cw=(400-12)/n; prev=None
for i,(name,(lab,pct,reset)) in enumerate(cols):
    cx=(6+cw*i+cw/2)*S; cy=92*S; r=int(cw/2-8)*S
    dial(d,cx,cy,r,pct,label=(lab,av(17,2)))
    ctext(d,(cx,180*S),f"{pct}%",din(50))
    if name!=prev:
        span=[j for j,c in enumerate(cols) if c[0]==name]
        gx=(6+cw*(span[0]+span[-1]+1)/2)*S
        logo(img,"claude-mono.png" if name=="Claude" else "chatgpt-mono.png",gx,252*S,44); prev=name
finish(img,sys.argv[1]+"/D-logos.png")

def row(variant,out):
    img=Image.new('L',(W,H),255); d=ImageDraw.Draw(img)
    cols=[(n,w) for n,ws in DATA for w in ws]; n=len(cols); cw=400/n
    for i,(name,(lab,pct,reset)) in enumerate(cols):
        cx=(cw*i+cw/2)*S; cy=88*S; r=int(cw/2-6)*S
        lg="claude-mono.png" if name=="Claude" else "chatgpt-mono.png"
        if variant=="E":
            dial(d,cx,cy,r,pct,label=(lab,av(17,2)))
            ctext(d,(cx,178*S),f"{pct}%",din(52))
            logo(img,lg,cx,250*S,44)
        else:
            dial(d,cx,cy,r,pct)
            ctext(d,(cx,178*S),f"{pct}%",din(52))
            tw=d.textlength(lab,font=av(22,2)); gap=8*S; lw=36*S; x0=cx-(lw+gap+tw)/2
            logo(img,lg,x0+lw/2,250*S,36); d.text((x0+lw+gap,250*S),lab,font=av(22,2),fill=0,anchor="lm")
    finish(img,out)
row("E",sys.argv[1]+"/E-no-frame.png"); row("F",sys.argv[1]+"/F-logo-and-window.png")

def rowv(out,ends=False,leftword=False,stale=None):
    img=Image.new('L',(W,H),255); d=ImageDraw.Draw(img)
    cols=[(n,w) for n,ws in DATA for w in ws]; n=len(cols); cw=400/n
    for i,(name,(lab,pct,reset)) in enumerate(cols):
        cx=(cw*i+cw/2)*S; cy=88*S; r=int(cw/2-6)*S
        lg="claude-mono.png" if name=="Claude" else "chatgpt-mono.png"
        dial(d,cx,cy,r,pct,label=(lab,av(17,2)))
        if ends:
            for t,a in (("E",150),("F",30)):
                rr=r*0.62; ctext(d,(cx+rr*math.cos(math.radians(a))-(0 if t=="E" else 0),cy+rr*math.sin(math.radians(a))+r*0.05),t,av(14,0))
        num=("~" if stale else "")+f"{pct}%"
        if leftword:
            f=din(50); fw=d.textlength(num,font=f); lw=d.textlength(" left",font=av(18,2)); x0=cx-(fw+lw)/2
            d.text((x0,178*S),num,font=f,fill=0,anchor="lm"); d.text((x0+fw,186*S),"left",font=av(18,2),fill=0,anchor="lm")
        else: ctext(d,(cx,178*S),num,din(50))
        logo(img,lg,cx,246*S,40)
    if stale:
        f=av(15,2); tw=d.textlength(stale,font=f); pw=tw+20*S; y=284*S
        d.rounded_rectangle([200*S-pw/2,y-11*S,200*S+pw/2,y+11*S],radius=11*S,fill=0)
        d.text((200*S,y),stale,font=f,fill=255,anchor="mm")
    finish(img,out)
O=sys.argv[1]
rowv(O+"/G-EF.png",ends=True)
rowv(O+"/H-left.png",leftword=True)
rowv(O+"/H-left-stale.png",leftword=True,stale="as of 3:10 PM")
rowv(O+"/G-EF-stale.png",ends=True,stale="as of 3:10 PM")

def stale_view(out,numbers=True,stamp="as of 3:10 PM"):
    img=Image.new('L',(W,H),255); d=ImageDraw.Draw(img)
    cols=[(n,w) for n,ws in DATA for w in ws]; n=len(cols); cw=400/n
    for i,(name,(lab,pct,reset)) in enumerate(cols):
        cx=(cw*i+cw/2)*S; cy=88*S; r=int(cw/2-6)*S
        dial(d,cx,cy,r,pct,needle=False,label=(lab,av(17,2)))
        for t,a in (("E",150),("F",30)):
            rr=r*0.62; ctext(d,(cx+rr*math.cos(math.radians(a)),cy+rr*math.sin(math.radians(a))+r*0.05),t,av(14,0))
        if numbers: ctext(d,(cx,178*S),f"{pct}%",din(50))
        logo(img,"claude-mono.png" if name=="Claude" else "chatgpt-mono.png",cx,(246 if numbers else 200)*S,40)
    f=av(16,2); tw=d.textlength(stamp,font=f); pw=tw+24*S; y=(284 if numbers else 262)*S
    d.rounded_rectangle([200*S-pw/2,y-13*S,200*S+pw/2,y+13*S],radius=13*S,fill=0)
    d.text((200*S,y),stamp,font=f,fill=255,anchor="mm")
    finish(img,out)
stale_view(sys.argv[1]+"/S1-stale-numbers.png")
stale_view(sys.argv[1]+"/S2-stale-bare.png",numbers=False,stamp="Not updated since 3:10 PM")

def final(out,stale=()):
    img=Image.new('L',(W,H),255); d=ImageDraw.Draw(img)
    cols=[(n,w) for n,ws in DATA for w in ws]; n=len(cols); cw=400/n
    for i,(name,(lab,pct,reset)) in enumerate(cols):
        cx=(cw*i+cw/2)*S; cy=88*S; r=int(cw/2-6)*S; st=name in stale
        dial(d,cx,cy,r,pct,needle=not st,label=(lab,av(17,2)))
        for t,a in (("E",150),("F",30)):
            rr=r*0.62; ctext(d,(cx+rr*math.cos(math.radians(a)),cy+rr*math.sin(math.radians(a))+r*0.05),t,av(14,0))
        if st:
            f=av(20,2); pw=d.textlength("stale",font=f)+28*S; y=178*S
            d.rounded_rectangle([cx-pw/2,y-16*S,cx+pw/2,y+16*S],radius=16*S,fill=0); d.text((cx,y),"stale",font=f,fill=255,anchor="mm")
        else: ctext(d,(cx,178*S),f"{pct}%",din(50))
        logo(img,"claude-mono.png" if name=="Claude" else "chatgpt-mono.png",cx,246*S,40)
    finish(img,out)
final(sys.argv[1]+"/Z-normal.png"); final(sys.argv[1]+"/Z-codex-stale.png",stale=("Codex",)); final(sys.argv[1]+"/Z-all-stale.png",stale=("Claude","Codex"))
