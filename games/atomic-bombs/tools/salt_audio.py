"""Original score and concrete sound effects for Salt Light.
All source signals are synthesized locally. No samples or network are used.
Run once in a checkout with NumPy, SciPy and ffmpeg. Never overwrite assets.
"""
from pathlib import Path
import math, json, subprocess, re, hashlib, wave, shutil
import numpy as np
from scipy import signal
ROOT=Path(__file__).resolve().parents[1]
OUT=ROOT/'assets/audio/salt_v3'
RATE=48000
N=24*RATE
RNG=np.random.default_rng(7319)
TAU=math.tau
def axis(n):return np.arange(n)/RATE
T=axis(N)

def filtered(n,lo,hi):
    sos=signal.butter(3,[lo,hi],fs=RATE,btype='bandpass',output='sos')
    x=signal.sosfilt(sos,RNG.normal(size=n))
    return x/max(1e-8,np.std(x))

def env(n,attack=.008,tail=.04):
    t=axis(n)
    return np.minimum(1,t/attack)*np.minimum(1,(n/RATE-t)/tail)

def place(a,when,x,pan=0):
    i=round(when*RATE); n=min(len(x),N-i)
    if n<=0:return
    a[i:i+n,0]+=x[:n]*math.sqrt(.5-.5*pan)
    a[i:i+n,1]+=x[:n]*math.sqrt(.5+.5*pan)

def chime(a,at,f,d,g,pan,rough=.16):
    x=axis(round(RATE*d))
    q=(np.sin(TAU*f*x)+.32*np.sin(TAU*(2.03+rough)*f*x)+.14*np.sin(TAU*3.09*f*x))
    q*=np.exp(-5*x/d)*env(len(x),.003,.014)
    place(a,at,q*g,pan)

def knock(a,at,d,g,lo,hi,pan):
    x=axis(round(RATE*d))
    n=filtered(len(x),lo,hi)*np.exp(-5*x/d)*env(len(x),.0015,.018)
    place(a,at,n*g,pan)

def bed():
    a=np.zeros((N,2))
    for j in range(2):
        a[:,j]=.028*filtered(N,90,520)*(.65+.28*np.sin(.92*T+j*.31)+.17*np.sin(.38*T))
        a[:,j]+=.008*filtered(N,1820,3040)*(.61+.31*np.sin(.64*T+j))
        a[:,j]+=.034*np.sin(TAU*49.98*T+np.sin(.128*T)+j*.17)
    for k in range(6):
        f=78*(1+.004*k)*(1 if k<3 else 1.493)
        p=.013*np.sin(TAU*f*T+.83*k+np.sin(T*.38+k))*(.57+.39*np.sin(T*(.46+.039*k)+k*.7))
        place(a,0,p,(-.58 if k%2 else .58))
    return a

def city():
    a=bed()
    # Wheel joints, old suspension and a hanging enamel sign.
    for j in range(25):
        t=.21+.39*j+.025*math.sin(j)
        knock(a,t,.143,.044,82,312,math.sin(t*.49)*.63)
        knock(a,t+.049,.094,.014,600,2800,.3)
    for j in range(5):chime(a,7.36+.61*j,557+13*j,.82,.023,.55)
    chime(a,8.06,762,2.4,.039,-.37)
    chime(a,8.22,1490,1.3,.018,.5)
    chime(a,10.48,454,1.1,.035,-.34)
    # Almost silence before the sky changes.
    a*=np.interp(T,[0,9.3,11.44,12.05,15.,20.,23.4,24],[.79,1,.04,.05,.6,.58,.72,0])[:,None]
    return a

def shared():
    a=np.zeros((N,2))
    # A low orchestral punctuation, not a reconstruction of a real event.
    for k in range(2):
        t=axis(5*RATE)
        low=.21*np.sin(TAU*(44*t+29*(1-np.exp(-2.*t))))*np.exp(-1.35*t)
        low+=.178*filtered(len(t),34,158)*np.exp(-1.54*t)
        low+=.087*filtered(len(t),216,869)*np.exp(-2.51*t)
        low+=.031*filtered(len(t),1850,6860)*np.exp(-3.2*t)
        place(a,12,low*env(len(t),.039,.061),-.55 if k==0 else .55)
    for j in range(6):chime(a,12.09+j*.03,498+361*j,3.8,.028,-.8+.3*j)
    knock(a,14.5,.52,.085,390,2390,-.51)
    chime(a,14.505,391,1.12,.071,-.64)
    for j in range(7):
        cue=14.67+.329*j
        p=-.76+j*.16
        knock(a,cue,.54,.116,88,408,p)
        knock(a,cue+.44,.92,.128,48,212,p*.82)
        knock(a,cue+.62,.54,.041,780,2770,p)
        for k in range(6):
            pos=cue+RNG.uniform(.19,1.5)
            chime(a,pos,RNG.uniform(1433,3944),RNG.uniform(.14,.83),RNG.uniform(.011,.026),RNG.uniform(-.88,.88))
    # Four shutter cues; the sharp marker at 16 s is shared by all edits.
    for j in range(4):
        cue=15+j*.5
        knock(a,cue,.095,.074 if j!=2 else .164,1110,6300,.43)
        chime(a,cue,1313 if j!=2 else 2185,.18,.048 if j!=2 else .141,.57)
    for j in range(21):
        knock(a,17.4+j*.21+RNG.uniform(0,.14),.12,.014,510,1941,RNG.uniform(-1,1))
    chime(a,19.1,862,2.1,.035,-.29)
    knock(a,22.94,.09,.087,276,1502,-.12)
    return a

def skies():
    a=np.zeros((N,2))
    for j in range(2):
        speed=.23+.76*np.sin(.25*T+.2*j)**2
        a[:,j]=(.061*filtered(N,70,335)+.021*filtered(N,355,1133))*speed
        a[:,j]+=.016*np.sin(TAU*(284*T+.81*np.sin(T*3.14))+j*.58)*speed
    return a*np.interp(T,[0,.82,4.2,5.2,7.5,8,10.8,11.7,12,24],[0,1,.71,.12,.17,.81,1,0,0,0])[:,None]

def meter(x):
    p=subprocess.run(['ffmpeg','-hide_banner','-nostats','-f','f32le','-ar',str(RATE),'-ac','2','-i','pipe:0',
        '-af','loudnorm=I=-14.6:LRA=14:TP=-1.5:print_format=json','-f','null','-'],
        input=x.astype('<f4').tobytes(),capture_output=True,check=True)
    s=p.stderr.decode(errors='replace')
    data=json.loads(s[s.rfind('{'):s.rfind('}')+1])
    return float(data['input_i']),float(data['input_tp'])

def save(name,a):
    a=signal.sosfilt(signal.butter(2,27,btype='highpass',fs=RATE,output='sos'),a,axis=0)
    a*=np.interp(T,[0,.12,23.18,23.5,24],[0,1,1,0,0])[:,None]
    y=a/max(1e-8,np.std(a))
    for strength in [3.0,2.4,2.,1.61,1.32,1.14,.91,.78,.62]:
        out=.83*np.tanh(y/strength)
        i,tp=meter(out)
        g=-14.65-i
        if tp+g< -1.32:break
    out*=10**(min(g,-1.35-tp)/20)
    pcm=np.rint(out*32767.).clip(-32767,32767).astype('<i2')
    i,tp=meter(pcm/32768.)
    fn=OUT/(name+'.wav')
    with fn.open('xb') as stream, wave.open(stream,'wb') as w:
        w.setparams((2,2,RATE,N,'NONE','not compressed')); w.writeframes(pcm.tobytes())
    assert len(pcm)==1152000
    print(name,'stereo PCM16 48000',len(pcm),'samples','I',i,'TP',tp,hashlib.sha256(fn.read_bytes()).hexdigest())

def main():
    if not shutil.which('ffmpeg'):raise SystemExit('Need ffmpeg for loudness checks')
    OUT.mkdir(exist_ok=True,parents=True)
    assert OUT.resolve()==OUT
    if any((OUT/(k+'.wav')).exists() for k in ['last_lamp','over_roofs','inside','street']):raise SystemExit('Existing audio will not be overwritten')
    beds=city()
    mix=beds+shared()
    dry=signal.sosfilt(signal.butter(3,1970,fs=RATE,btype='lowpass',output='sos'),mix,axis=0)
    dry+=.11*bed()
    ramp=np.interp(T,[0,3.89,4.14,13.89,14.15,15.92,16.09,20.87,21.08,24],[0,0,1,1,0,0,1,1,0,0])[:,None]
    save('last_lamp',dry*(1.-ramp)+mix*ramp)
    save('over_roofs',mix+skies())
    save('inside',dry)
    save('street',mix)
if __name__=='__main__':main()
