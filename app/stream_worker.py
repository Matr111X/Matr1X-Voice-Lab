"""One serialized local MLX process, released after 5 min idle. No sample files."""
import json,os,select,subprocess as sp,sys,time
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parent))
BASE=Path(__file__).resolve().parent
def _models_root():
    ext=Path.home()/'Library/Application Support/Matr1X Voice Lab'
    return ext if (ext/'models').is_dir() or (ext/'qwen').is_dir() else BASE
NO_SPEECH_THRESHOLD=0.6
models={'large':'large-v3','turbo':'model'}
_worker=None

def decode(blob,model,boost,guard=True,overlap=False,diag=False,vad='v2',gate=True):
    global _worker
    if _worker is None or _worker.poll() is not None:
        _worker=sp.Popen([sys.executable,'-I','-B',__file__],stdin=sp.PIPE,stdout=sp.PIPE,env=dict(os.environ,HF_HUB_OFFLINE='1'))
    w=_worker
    try:
        w.stdin.write(json.dumps([len(blob),model,boost,guard,overlap,diag,vad,gate]).encode()+b'\n');w.stdin.write(blob);w.stdin.flush()
        if not select.select([w.stdout],[],[],150)[0]:raise TimeoutError()
        response=json.loads(w.stdout.readline())
    except Exception:
        w.kill();w.wait();_worker=None;raise
    if 'text' not in response:raise ValueError('Invalid audio')
    return json.dumps(response).encode()

def prepare(blob,boost):
    import numpy as np
    args=[str(BASE/'bin/ffmpeg'),'-nostdin','-v','error','-protocol_whitelist','pipe','-i','pipe:0','-ac','1','-ar','16000']
    if boost:args+=['-af','highpass=f=75,equalizer=f=3000:t=q:w=1:g=3']
    raw=sp.check_output(args+['-t','121','-f','f32le','-'],input=blob,timeout=30,stderr=sp.DEVNULL)
    a=np.frombuffer(raw,dtype='<f4')
    if not 0<len(a)<=16000*120 or not np.isfinite(a).all():raise ValueError()
    peak=float(np.abs(a).max())
    if boost and peak:a=a*min(2.0,.95/peak)
    return a

ZH_PROMPT="Keep English words as-is, do not translate."
EN_PROMPT="不要翻译。中文保留中文，英文保留英文，逐字转写原文。Do not translate between Chinese and English."

def dedup_repeats(text):
    import re
    prev=None
    while prev!=text:
        prev=text
        text=re.sub(r'([\u4e00-\u9fff]{1,4}|[a-zA-Z]+)\s*[,，]\s*\1(?:[,，]\s*\1)+', r'\1,\1', text)
    prev=None
    while prev!=text:
        prev=text
        text=re.sub(r'(.{2,60}?[。.!！?？])\s*\1(?:\s*\1)*', r'\1', text)
    return text

def decode_language(a, net):
    # 先看整段是否纯单一语言；混合时才用「开头相反」策略
    import mlx.core as mx
    from mlx_whisper.audio import N_FRAMES,N_SAMPLES,log_mel_spectrogram,pad_or_trim
    full_mel=pad_or_trim(log_mel_spectrogram(a,n_mels=net.dims.n_mels,padding=N_SAMPLES),N_FRAMES,axis=-2).astype(mx.float16)
    _,fp=net.detect_language(full_mel)
    if fp['en']<0.001:return 'zh'   # 纯中文（或极短英文词）→ zh
    if fp['zh']<0.001:return 'en'   # 纯英文 → en
    # 混合：检测开头（前 0.3 秒）语言，返回【相反】的解码语言
    head=a[:4800]
    head_mel=pad_or_trim(log_mel_spectrogram(head,n_mels=net.dims.n_mels,padding=N_SAMPLES),N_FRAMES,axis=-2).astype(mx.float16)
    _,hp=net.detect_language(head_mel)
    start='zh' if hp['zh']>hp['en'] else 'en'
    return 'en' if start=='zh' else 'zh'

def bilingual_language(a,model):
    import mlx.core as mx
    from mlx_whisper.transcribe import ModelHolder
    net=ModelHolder.get_model(str(model),mx.float16)
    return decode_language(a,net)

def _fast(a,net):
    """≤30s 快速路径：encoder 只跑一次，detect 与 decode 复用 encoder 输出。"""
    import mlx.core as mx
    from mlx_whisper.audio import N_FRAMES,N_SAMPLES,log_mel_spectrogram,pad_or_trim
    from mlx_whisper.decoding import DecodingOptions
    mel=pad_or_trim(log_mel_spectrogram(a,n_mels=net.dims.n_mels,padding=N_SAMPLES),N_FRAMES,axis=-2).astype(mx.float16)
    af=net.encoder(mel[None]);af0=af[0]
    language=decode_language(a,net)
    res=net.decode(af0,DecodingOptions(language=language,task='transcribe',temperature=0.0,fp16=True,prompt=ZH_PROMPT if language=='zh' else EN_PROMPT))
    return language,res.text,[{'text':res.text,'no_speech_prob':res.no_speech_prob}]

def recognize(blob,name,boost,guard=True,overlap=False,diag=False,vad='v2',gate=True):
    import numpy as np,mlx_whisper
    model=_models_root()/'models'/models[name]
    if not model.is_dir():raise FileNotFoundError()
    if not blob:
        from mlx_whisper.transcribe import ModelHolder
        import mlx.core as mx
        net=ModelHolder.get_model(str(model),mx.float16)
        mx.eval(net.parameters())
        return dict(text='',ready=True)
    a=prepare(blob,boost)
    t=time.monotonic()
    stats={} if diag and guard else None
    detail={'vad':stats} if diag else {}
    if guard:
        from human_voice import has_voice
        # A forced split replays 650 ms for context. Only new audio can justify a new segment.
        fresh=a[10400:] if overlap else a
        if not has_voice(fresh,stats,vad):
            return dict(text='',model=name,seconds=round(len(a)/16000,2),elapsed=round(time.monotonic()-t,3),skipped='no_voice',**detail)
    import mlx.core as mx
    from mlx_whisper.transcribe import ModelHolder
    from mlx_whisper.audio import N_SAMPLES
    net=ModelHolder.get_model(str(model),mx.float16)
    if len(a)<=N_SAMPLES:
        language,text,segs=_fast(a,net)
    else:
        language=bilingual_language(a,model)
        result=mlx_whisper.transcribe(a,path_or_hf_repo=str(model),language=language,task='transcribe',temperature=0.0,verbose=None,initial_prompt=ZH_PROMPT if language=='zh' else EN_PROMPT)
        text=result['text'];segs=result.get('segments',[])
    text=dedup_repeats(text)
    detail['language']=language
    if diag:detail['no_speech']={'segments':len(segs),'max':round(max((s.get('no_speech_prob') or 0.0 for s in segs),default=0.0),4),'dropped':0}
    if gate and segs:
        # Whisper's own no-speech estimate is decisive on silence/noise: hallucinated
        # text carries no_speech_prob ~0.83-0.88, real speech stays <= ~0.25.
        kept=[s for s in segs if (s.get('no_speech_prob') or 0.0) <= NO_SPEECH_THRESHOLD]
        dropped=len(segs)-len(kept)
        if diag:detail['no_speech']['dropped']=dropped
        if dropped:text=''.join((s.get('text') or '').strip() for s in kept).strip()
    if gate and segs and not text.strip():
        return dict(text='',model=name,seconds=round(len(a)/16000,2),elapsed=round(time.monotonic()-t,2),skipped='no_speech',**detail)
    return dict(text=text,model=name,seconds=round(len(a)/16000,2),elapsed=round(time.monotonic()-t,2),**detail)

if __name__=='__main__':
    while select.select([sys.stdin],[],[],300)[0]:
        line=sys.stdin.buffer.readline()
        if not line:break
        n,name,boost,guard,overlap,diag,vad,gate=json.loads(line)
        try:print(json.dumps(recognize(sys.stdin.buffer.read(n),name,boost,guard,overlap,diag,vad,gate)),flush=True)
        except Exception:print('{}',flush=True)