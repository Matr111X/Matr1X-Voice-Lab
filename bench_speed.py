import sys,os,time,json
sys.path.insert(0, os.getcwd())
import stream_worker as sw
import numpy as np

wav = sys.argv[1]
blob = open(wav,'rb').read()

def t(name, fn, n=1):
    best=9e9
    for _ in range(n):
        t0=time.monotonic(); r=fn(); best=min(best, time.monotonic()-t0)
    print(f'{name}: {best:.3f}s')
    return r

# 1. 预处理 ffmpeg + boost
a = t('1. prepare (ffmpeg+boost)', lambda: sw.prepare(blob, True), 2)

# 2. VAD
from human_voice import has_voice
v = t('2. VAD v2', lambda: has_voice(a, None, 'v2'), 3)

# 3. 语言检测（冷：含模型加载；热）
model_path = sw.BASE/'models'/'model'  # turbo
lang = t('3a. 语言检测 (冷, 含模型加载)', lambda: sw.bilingual_language(a, model_path), 1)
lang = t('3b. 语言检测 (热)', lambda: sw.bilingual_language(a, model_path), 3)

# 4. Whisper 转写（热）
import mlx_whisper
t0=time.monotonic()
res = mlx_whisper.transcribe(a, path_or_hf_repo=str(model_path), language=lang, task='transcribe', temperature=0.0, verbose=None)
print(f'4. Whisper 转写 (热): {time.monotonic()-t0:.3f}s  -> {res["text"]!r}')

# 5. 简繁
from script_forms import forms
t0=time.monotonic(); f=forms(res['text']); print(f'5. 简繁: {time.monotonic()-t0*1000:.4f}ms')

# 6. 标点
from punctuation import restore
t0=time.monotonic(); out=restore(res['text']); print(f'6. 标点: {time.monotonic()-t0:.3f}s')

# 7. 完整冷启动 decode（新进程视角：首次加载模型+全链路）
import stream_worker
t0=time.monotonic()
r = json.loads(sw.decode(blob, 'turbo', True, True, False, False, 'v2', True))
print(f'7. 完整 decode 冷启动: {time.monotonic()-t0:.3f}s -> {r["text"]!r}')
