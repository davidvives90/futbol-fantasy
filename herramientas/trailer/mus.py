import numpy as np
from scipy.signal import butter,sosfilt
from scipy.io import wavfile
R=48000;N=R*20;o=np.zeros((N+R*4,2));rev=np.zeros(N+R*4);g=np.random.default_rng(4)
def put(x,t,v=1,pan=0,r=0):
    i=int(t*R);x=x[:len(o)-i];o[i:i+len(x),0]+=x*v*min(1,1-pan);o[i:i+len(x),1]+=x*v*min(1,1+pan);rev[i:i+len(x)]+=x*v*r
T=lambda d:np.arange(int(d*R))/R
F=lambda x,f,k:sosfilt(butter(2,f,k,fs=R,output='sos'),x)
def fade(x,a=.002,b=.01):
    a=int(a*R);b=int(b*R);x=x.copy();x[:a]*=np.linspace(0,1,a);x[-b:]*=np.linspace(1,0,b);return x
def kick():t=T(.35);return fade(np.sin(2*np.pi*(48*t+110/28*(1-np.exp(-28*t))))*np.exp(-9*t)+.25*F(g.normal(size=len(t)),3000,'high')*np.exp(-300*t))
def clap():
    t=T(.28);e=sum(np.where(t>=d,np.exp(-(t-d)*(120 if d<.02 else 22)),0) for d in(0,.01,.022));return fade(F(g.normal(size=len(t)),[900,5500],'band')*e)
def hat(d=.05):t=T(d+.03);return fade(F(g.normal(size=len(t)),8000,'high')*np.exp(-t/d*3))
def mid(m):return 440*2**((m-69)/12)
def pluck(m,d=.5):t=T(d);f=mid(m);x=sum(np.sin(2*np.pi*f*k*t)*np.exp(-t*(5+4*k))/k for k in(1,2,3,5));return fade(x)
def bass(m,d):t=T(d);f=mid(m);return fade(np.tanh(1.6*(np.sin(2*np.pi*f*t)+.35*np.sin(4*np.pi*f*t)))*np.exp(-2.5*t),.004,.03)
def pad(ms,d):
    t=T(d);x=0
    for m in ms:
        for c in(-.06,.05):x=x+2*((mid(m+c)*t+g.random())%1)-1
    return fade(F(x/len(ms),1500,'low'),.05,.15)
def pop(f):t=T(.12);return fade(np.sin(2*np.pi*(f*t+f*.9*t*t*4))*np.exp(-32*t))
def sweep(d,up=True):t=T(d);n=g.normal(size=len(t));y=F(n,[1200,7000],'band')*(t/d if up else 1-t/d)**2.2;return fade(y,.01,.01)
# caos
for i,t in enumerate([.05,.4,.7,.95,1.1,1.22,1.34,1.44,1.54,1.63,1.71,1.79]):put(pop([880,660,990,740,587,830][i%6]),t,.34,(-1)**i*.4,.15)
t=T(1.95);put(fade(np.sin(2*np.pi*(40*t+9*t*t))*(t/1.95)**2,.01,.004),.05,.4);put(sweep(1.4),.59,.13)
t=T(.9);put(fade(np.sin(2*np.pi*46*t)*np.exp(-5*t),.002,.2),2.06,.8,0,.35)
put(sweep(.5),2.5,.16)
# Am F C G, compas de 2 s desde 3.0 -> caida en 17.5
CH=[(57,[69,72,76]),(53,[69,72,77]),(48,[67,72,76]),(55,[67,71,74])]
for b in range(29):
    t=3+b*.5
    if t>=17.5:break
    ro,ch=CH[(b//4)%4];full=t>=5.5
    if t<16 or b%1==0:put(kick(),t,.85)
    if b%2==1:put(clap(),t,.42,0,.25)
    if full:
        for q in(.25,):put(hat(),t+q,.16,.25)
        for q in(.125,.375):put(hat(.03),t+q,.07,-.25)
    for q,v in((.0,.0),(.25,.5),(.375,.35)):
        if v:put(bass(ro-12 if ro>50 else ro-12,.16 if q==.25 else .12),t+q,v)
    arp=[0,2,1,2] if b%2==0 else [2,0,1,2]
    for k in range(4):
        if (k in(0,1,3)):put(pluck(ch[arp[k]]+(12 if t>=11.5 and k==3 else 0)),t+k*.125,.17,(k-1.5)*.35,.35)
    if b%4==0 and full:
        d=min(2,17.5-t);p=pad([ro]+ch,d);tt=T(d)[:len(p)];duck=1-.65*np.exp(-((tt%.5))*9);put(p*duck,t,.2,0,.3)
# efectos a imagen
put(pop(1200),4.27,.5,.3,.3);put(pluck(88),4.3,.28,.3,.5)
for i in range(14):put(pop(900+i*45),8.62+i*.04,.16,(i%7-3)/4,.1)
for i,m in enumerate([76,79,81,88]):put(pluck(m),10+i*.25,.24,0,.4)
for i in range(6):put(clap(),16+i*.25,.3,0,.15)
for a in(5,7,9,11,13.5,15.5):put(sweep(.5),a,.07)
put(sweep(1),16.5,.13)
# final
put(kick(),17.5,1);t=T(2.4);put(np.sin(2*np.pi*43.65*t)*np.exp(-2.2*t),17.5,.5)
for m,d in zip([60,64,67,72,76,84],range(6)):put(pluck(m,2),17.5+d*.03,.45,(d-2.5)/4,.7)
put(pad([48,60,64,67,72],2.4)*np.exp(-1.3*T(2.4)),17.5,.75,0,.6)
for i,m in enumerate([79,84]):put(pluck(m,1.2),18.9+i*.14,.36,0,.7)
# reverb
n=int(1.5*R);e=np.exp(-4.5*np.arange(n)/R)
for c in(0,1):
    ir=F(F(g.normal(size=n)*e,5000,'low'),300,'high');ir/=np.sqrt((ir**2).sum());L=len(rev)+n;o[:,c]+=.5*np.fft.irfft(np.fft.rfft(rev,L)*np.fft.rfft(ir,L),L)[:len(rev)]
x=o[:N];x=np.tanh(x/np.abs(x).max()*1.6);x*=.84/np.abs(x).max();f=int(.6*R);x[-f:]*=np.linspace(1,0,f)[:,None]**1.5
wavfile.write('m.wav',R,(x*32767).astype(np.int16))
for i in range(0,20,1):print(i,round(20*np.log10(np.sqrt((x[i*R:(i+1)*R]**2).mean())),1),end=' | ')
