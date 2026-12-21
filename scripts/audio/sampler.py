"""Make the short off-island listening copy. Only local masters are used."""
from pathlib import Path
import subprocess
import numpy as np
import soundfile as sf
from press import FS, GAME, ROOT, edge, file, peak

# Seconds into the sampler, piece, source offset, excerpt length.
MIX=[(0., "sprout", 37., 13.),(11.8, "postcard", 40., 13.5),
     (24.1, "paperboats", 40.5, 11.),(33.9, "low_tide", 67.8, 12.8),
     (45.5, "ink", 68.8, 10.6),(54.9,"docklights",40.,11.),
     (64.7,"lanterns",39.2,12.3)]
FX=[(.12,"dial"),(10.9,"satchel"),(22.72,"plant"),(23.75,"hammer"),
    (32.3,"print"),(33.27,"camera"),(44.77,"connect"),(54.3,"cassette"),
    (63.8,"eject"),(64.5,"disc")]

def main():
    y=np.zeros((77*FS,2))
    for sec,key,offset,duration in MIX:
        start=round(sec*FS)
        take,sr=sf.read(file(key),start=round(offset*FS),frames=round(duration*FS),always_2d=True)
        assert sr==FS and take.shape[1]==2
        y[start:start+len(take)]+=edge(take,1.6,2.8 if key=="lanterns" else 1.65)
    for sec,key in FX:
        start=round(sec*FS)
        sample,sr=sf.read(file(key),always_2d=True)
        assert sr==FS
        y[start:start+len(sample)]+=sample*.84
    y*=min(1.34,.77/peak(y))
    destination=ROOT/"docs/evidence/native/Cove-Radio.mp3"
    destination.parent.mkdir(parents=True,exist_ok=True)
    subprocess.run(["ffmpeg","-v","error","-y","-f","f32le","-ar",str(FS),"-ac","2","-i","pipe:0",
        "-i",str(GAME/"art/low_tide.png"),"-map","0:a","-map","1:v","-c:a","libmp3lame","-b:a","216k",
        "-c:v","copy","-disposition:v","attached_pic","-id3v2_version","3","-metadata","title=Cove Radio • Island sampler",
        "-metadata","album=Puffin Bay","-metadata","artist=GameOS","-metadata:s:v","title=Low Tide",
        "-metadata:s:v","comment=Cover (front)",str(destination)],check=True,input=y.astype("<f4").tobytes())
    samples,sr=sf.read(destination)
    assert sr==FS and len(samples)==len(y) and peak(samples)<.95
    print(f"{destination}   {len(samples)/sr:.1f} seconds")
if __name__=="__main__":
    main()

