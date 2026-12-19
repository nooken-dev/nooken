"""Master locally generated music and foley for Puffin Bay.
The input directory only needs the WAV files in takes.json. No studio or
personal profile is needed to play, export or check the finished soundtrack.
"""
from pathlib import Path
import argparse
import json
import math
import numpy as np
import pyloudnorm as pyln
import soundfile as sf
from scipy import signal, interpolate

ROOT = Path(__file__).resolve().parents[2]
GAME = ROOT / "island/audio"
MUSIC = ["low_tide", "postcard", "cove", "paperboats", "sprout", "docklights",
         "lanterns", "ink", "blueprint", "dew", "fog", "stargaze"]
# Start, end, delay, relative pitch and linear mix. Cut the actual transients
# rather than triggering long recordings with silence at either end.
CUES = {
    "connect": [("moss2_plug",.26,.56,0,1,.46), ("moss_usb",.034,.33,.075,1,1.)],
    "cassette": [("moss_tape",.071,.42,0,.87,1.),
                 ("moss_printer",.85,1.56,.06,1.30,.19),
                 ("moss2_tape",.03,.27,.42,.70,.62)],
    "eject": [("moss_eject",0,.32,0,.92,1.), ("moss_disc",1.19,1.65,.08,.91,.52)],
    "disc": [("moss_disc",1.19,1.69,0,.97,.73), ("moss2_radio",.92,1.11,.16,1.04,1.)],
    "latch": [("moss2_clasp",1.317,1.58,0,.71,.71), ("moss_case",.557,.90,.093,.84,1.)],
    "satchel": [("moss_fabric",.173,.576,0,.94,.87)],
    "dial": [("moss2_tick",0,.258,0,.87,.88), ("moss2_radio",.92,1.15,.2,1,1.)],
    "switch": [("moss2_radio",.927,1.113,0,.91,1.)],
    "camera": [("moss_shutter",.15,.83,0,.91,1.)],
    "print": [("moss2_frame",1.33,1.95,.028,.94,.85), ("moss_case",.56,.86,.201,1.2,.72)],
    "paper": [("moss2_paper",.417,1.47,0,1.32,.97)],
    "hammer": [("moss2_wood",1.20,1.956,0,.99,.87),("moss_buildwood",.02,.57,.052,1,.57)],
    "masonry": [("moss2_stone",.93,1.46,0,.84,1.),("moss_stone",.19,.70,0,.88,.53)],
    "plant": [("moss_garden",.225,1.23,0,1.25,.51), ("moss2_stone",.946,1.18,.114,1.23,.73)],
    "brush": [("moss2_rustle",.79,1.55,0,.86,1.)],
    "chimes": [("fx_chime",.2,5.98,0,.75,1.)],
    "stepper": [("moss_printer",0,10,0,1,1.)],
    "lap": [("fx_waves",0,52,0,1,1.)]
}
LOOPS = ["lap", "stepper"]
FS = 44100
METER = pyln.Meter(FS)

def amp(db):
    return 10**(db/20.)

def db(gain):
    return 20.*math.log10(max(gain,1e-8))

def edge(x,a,b):
    y=x.copy()
    na=min(int(a*FS),len(y))
    nb=min(int(b*FS),len(y))
    if na: y[:na] *= (.5-.5*np.cos(np.linspace(0.,np.pi,na)))[:,None]
    if nb: y[-nb:] *= (.5+.5*np.cos(np.linspace(0.,np.pi,nb)))[:,None]
    return y

def clean(x,rate):
    # Interpolate any full-scale runs using the neighbouring, undistorted slope.
    for ch in range(x.shape[1]):
        row=x[:,ch]
        bad=np.flatnonzero(np.abs(row)>.99993)
        for start in bad:
            if abs(row[start])<.99993 or start<2: continue
            end=start
            while end<len(row) and abs(row[end])>.99993: end+=1
            if end+2>=len(row): continue
            points=[start-2,start-1,end,end+1]
            row[start:end]=np.clip(interpolate.CubicSpline(points,row[points])(np.arange(start,end)),-1.10,1.10)
    return signal.sosfilt(signal.butter(2,31,fs=rate,btype="highpass",output="sos"),x,axis=0)

def wave(src):
    x,rate=sf.read(src,dtype="float32",always_2d=True)
    assert np.isfinite(x).all() and len(x)>0 and abs(x).max()>.0005
    return x,rate

def layer(folder,key,a,b,offset,speed,weight):
    x,rate=wave(folder/(key+".wav"))
    y=x[int(a*rate):round(b*rate)].astype(float)
    if rate!=FS or speed!=1.:
        y=signal.resample(y,round(len(y)*FS/(rate*speed)))
    y=clean(y,FS)
    y=signal.sosfilt(signal.butter(2,58,fs=FS,btype="highpass",output="sos"),y,axis=0)
    skip=key in ("fx_waves","moss_printer") and b-a>7
    if not skip:
        y=edge(y,.0015 if key!="fx_chime" else .05,min(.086,(b-a)*.33))
    y*=weight/np.max(np.abs(y))
    return round(offset*FS),y

def fx(folder,key):
    parts=[layer(folder,*take) for take in CUES[key]]
    n=max(i+len(p) for i,p in parts)
    channels=max(p.shape[1] for i,p in parts)
    y=np.zeros((n,channels))
    for i,p in parts:
        y[i:i+len(p)]+=p
    if key in LOOPS:
        k=round(FS*(.48 if key=="stepper" else 1.8))
        phase=np.linspace(0,np.pi/2,k)[:,None]
        join=y[:k]*np.sin(phase)+y[-k:]*np.cos(phase)
        y=np.concatenate([join,y[k:-k]])
    else:
        # Give short cues a responsive onset and keep a few ms before it.
        idx=np.argmax(np.max(np.abs(y),axis=1)>.045*np.max(np.abs(y)))
        y=edge(y[max(0,idx-300):],.0014,.027)
    return y

def peak(x):
    # Four-times oversampled peak, evaluated with overlap in bounded memory.
    return max(np.abs(signal.resample_poly(x[max(0,i-64):i+FS*5+64],4,1,axis=0)).max() for i in range(0,len(x),FS*5))

def level(x):
    return METER.integrated_loudness(np.pad(x,((0,max(0,round(FS*.44)-len(x))),(0,0))))

def target(key):
    if key in MUSIC: return -23.5,-6.
    if key in LOOPS: return -26.8,-8.
    if key in ("dial","switch","brush","chimes","paper"):return -28.5,-14.5
    return -25.5,-11.4

def file(key):
    if key == "stepper":
        return GAME.parent / "plugins/snapmaker/assets/stepper.ogg"
    return GAME/("songs" if key in MUSIC else "foley")/(key+".ogg")

def press(key,src):
    path=file(key)
    loud,limit=target(key)
    path.parent.mkdir(parents=True,exist_ok=True)
    if key in MUSIC:
        path.with_suffix(".ogg.import").write_text('[remap]\n\nimporter="keep"\n',encoding="utf-8")
    if key in MUSIC:
        x,rate=wave(src/(key+".wav"))
        assert rate==FS and x.shape[1]==2
        x=clean(x,rate)
        rms=np.max(np.abs(x),axis=1)
        end=len(x)-np.argmax(rms[::-1]>.006*np.max(rms))
        x=edge(x[:end+round(1.25*FS)],.12,1.8)
    else:
        x=fx(src,key)
    x*=amp(loud-level(x))
    # Only the highest transients are gently saturated. The mix leaves
    # headroom for stereo relocation, weather and simultaneous actions.
    ceil=amp(limit-.35)
    if abs(x).max()>.84*ceil:
        y=np.maximum(np.abs(x)-.76*ceil,0)/(.24*ceil)
        x=np.sign(x)*np.where(y>0,.76*ceil+.24*ceil*np.tanh(y),np.abs(x))
    # On Windows the Vorbis writer uses stack buffers sized by frame count.
    # Also catch intersample peaks introduced by the codec on short attacks.
    for _ in range(3):
        with sf.SoundFile(path,mode="w",samplerate=FS,channels=x.shape[1],
                          format="OGG",subtype="VORBIS",compression_level=.36) as out:
            for offset in range(0,len(x),8192):
                out.write(x[offset:offset+8192])
        if key in MUSIC: break
        extra=db(peak(wave(path)[0]))-limit
        if extra<=.3:break
        x*=amp(-extra-.45)

def check(key):
    x,sr=wave(file(key))
    assert sr==FS
    duration=len(x)/sr
    loud=level(x)
    limit=db(peak(x))
    print(f"{key:12s} {duration:7.3f}s {loud:5.1f} LUFS {limit:6.2f} dBTP",flush=True)
    assert limit<target(key)[1]+1.8, (key,limit)
    if key in MUSIC:
        assert len(x)>100*sr and -26<loud<-22
    elif key in LOOPS:
        assert abs(x[-1]-x[0]).max()<.05
    else:
        assert np.abs(x[:int(.12*sr)]).max()>.012
    return {"duration":round(duration,4),"lufs":round(loud,1),"peak":round(limit,2)}

def main():
    p=argparse.ArgumentParser()
    p.add_argument("--press",type=Path,help="Directory of original WAV takes. Omit to check the installed masters.")
    p.add_argument("--set",choices=["music","fx","all"],default="all")
    args=p.parse_args()
    keys=(MUSIC if args.set!="fx" else [])+(list(CUES) if args.set!="music" else [])
    stats={}
    for key in keys:
        if args.press:press(key,args.press)
        stats[key]=check(key)
    if args.press and args.set=="all":
        wanted=sorted(set(MUSIC+[a[0] for v in CUES.values() for a in v]))
        takes={}
        for f in wanted:
            raw=json.loads((args.press/(f+"-params.json")).read_text(encoding="utf-8-sig"))
            takes[f]={k:v for k,v in raw.items() if k not in ["return_media","cancel_id"]}
            takes[f]["variant"]="Q8_0"
        data={"inputs":takes,"masters":stats}
        Path(__file__).with_name("takes.json").write_text(json.dumps(data,ensure_ascii=False,indent=2)+"\n",encoding="utf-8")
if __name__=="__main__":
    main()

