"""Gate decoding behind local Silero VAD.

v1 (default): 3 consecutive frames >= 0.4, or one frame >= 0.9 (early return).
v2: full scan, then hierarchical thresholds:
    >=0.9 for 2 consecutive frames, >=0.7 for 4, >=0.4 for 8 (256 ms).
The 0.4 band needs 8 frames to restore the original engine's 250 ms min-speech
gate, which the Lab's 96 ms gate had loosened and which false-positived on the
user's quiet room noise.
"""
from pathlib import Path
from functools import lru_cache
import numpy as np

@lru_cache(maxsize=1)
def session():
    import onnxruntime as ort
    cfg=ort.SessionOptions();cfg.intra_op_num_threads=cfg.inter_op_num_threads=1
    return ort.InferenceSession(str(Path(__file__).parent/'vad/silero_vad.onnx'),cfg,providers=['CPUExecutionProvider'])

def decide(run90,run70,run40,version='v1'):
    """Pure decision rule over max consecutive-run counts per confidence band."""
    if version=='v2':
        return run90>=2 or run70>=4 or run40>=8
    return run40>=3 or run90>=1

def _scan(audio):
    model=session();sr=np.array(16000,dtype=np.int64)
    state=np.zeros((2,1,128),np.float32);ctx=np.zeros((1,64),np.float32)
    frames=np.pad(audio,(0,(-len(audio))%512)).reshape(-1,512)
    for frame in frames:
        x=np.concatenate((ctx,frame[None,:]),axis=1)
        prob,state=model.run(None,{'input':x,'state':state,'sr':sr})
        ctx=x[:,-64:]
        yield float(prob.item())

def has_voice(audio,stats=None,version='v1'):
    peak=0.0;run40=run70=run90=0;cur40=cur70=cur90=0;n=0
    if not audio.size or not audio.any():
        if stats is not None:stats.update(peak=0,run40=0,run70=0,run90=0,ms=0,frames=0,version=version)
        return False
    for n,prob in enumerate(_scan(audio),1):
        peak=max(peak,prob)
        cur40=cur40+1 if prob>=.4 else 0;run40=max(run40,cur40)
        cur70=cur70+1 if prob>=.7 else 0;run70=max(run70,cur70)
        cur90=cur90+1 if prob>=.9 else 0;run90=max(run90,cur90)
        if version=='v1' and decide(run90,run70,run40,'v1'):
            if stats is not None:stats.update(peak=peak,run40=run40,run70=run70,run90=run90,ms=n*32,frames=n,version=version)
            return True
    voice=decide(run90,run70,run40,version)
    if stats is not None:stats.update(peak=peak,run40=run40,run70=run70,run90=run90,ms=n*32,frames=n,version=version)
    return voice
