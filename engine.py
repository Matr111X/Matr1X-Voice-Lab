"""Native Voice Lab: python -I -B engine.py, JSON line + n bytes per turn."""
import json
import os
from pathlib import Path
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parent
if not (ROOT / 'stream_worker.py').is_file():
    ROOT = ROOT.parent
sys.path.insert(0, str(ROOT))


def dispatch(req, blob):
    op = req['op']
    if bool(blob) != (op in ('decode', 'whole')):
        raise ValueError
    if op == 'ping':
        return {'ready': True}
    if op in ('context', 'punct'):
        text = req['text']
        if not isinstance(text, str) or not 0 < len(text) <= (160 if op == 'context' else 4000):
            raise ValueError
        if op == 'punct':
            from punctuation import restore
            start = time.perf_counter()
            return {'text': restore(text), 'ms': round((time.perf_counter() - start) * 1000, 1)}
        import context_lab
        mode = req['mode']
        if mode not in ('local', 'cloud', 'minimax'):
            raise ValueError
        consent = mode in ('cloud', 'minimax') and req.get('consent') is True
        key = req.get('key', '').strip() if consent else None
        return context_lab.run(text, mode, consent, key or None)

    import stream_worker
    boost = req.get('boost', True)
    guard = req.get('guard', True)
    overlap = req.get('overlap', False)
    diag = req.get('diag', False)
    gate = req.get('gate', True)
    vad = req.get('vad', 'v2')
    if vad not in ('v1', 'v2') or not all(type(x) is bool for x in (boost, guard, overlap, diag, gate)):
        raise ValueError
    if op == 'whole':
        from human_voice import has_voice
        stats = {} if diag else None
        voice = has_voice(stream_worker.prepare(blob, boost), stats, vad)
        return {'voice': bool(voice), **({'vad': stats} if diag else {})}
    model = req.get('model', 'large')
    if op == 'decode' and model == 'deepseek':
        if overlap or req.get('stream', False) is not False or req.get('whole', True) is not True:
            return {'error': 'DeepSeek 仅支持整段识别'}
        key = req.get('key', '').strip()
        if req.get('consent') is not True or not key:
            return {'error': '请确认上传整段音频并填写 DeepSeek Key'}
        from human_voice import has_voice
        audio = stream_worker.prepare(blob, boost)
        result = dict(model=model, seconds=round(len(audio) / 16000, 2))
        stats = {} if diag and guard else None
        if diag:
            result['vad'] = stats
        if guard and not has_voice(audio, stats, vad):
            result.update(text='', elapsed=0, skipped='no_voice')
        else:
            import deepseek_asr
            start = time.monotonic()
            text = deepseek_asr.asr(audio, key)
            result.update(text=text, elapsed=round(time.monotonic() - start, 3))
    elif op in ('decode', 'warm') and model in stream_worker.models:
        result = json.loads(stream_worker.decode(blob, model, boost, guard, overlap, diag, vad, gate))
    else:
        raise ValueError
    if op == 'decode':
        from script_forms import forms
        result.update(forms(result['text']))
    return result


def cleanup():
    for module, attr in (('stream_worker', '_worker'), ('context_lab', 'worker')):
        worker = getattr(sys.modules.get(module), attr, None)
        if worker is not None:
            try:
                worker.communicate(timeout=2)
            except subprocess.TimeoutExpired:
                worker.kill()
                worker.communicate()


def serve(source, output):
    while line := source.readline(65537):
        try:
            if len(line) > 65536 or not line.endswith(b'\n'):
                raise ValueError
            req = json.loads(line)
            n = req['n']
            if type(n) is not int or not 0 <= n <= 24_000_000:
                raise ValueError
            blob = source.read(n)
            if len(blob) != n:
                raise ValueError
        except Exception:
            # No reliable boundary for the next frame.
            print(json.dumps({'error': '请求格式错误或音频不完整'}), file=output, flush=True)
            return
        try:
            reply = json.dumps(dispatch(req, blob), allow_nan=False)
        except Exception:
            reply = json.dumps({'error': '处理失败，请检查输入和模型配置'})
        print(reply, file=output, flush=True)
        del req, blob, reply, line


if __name__ == '__main__':
    # Reserve the original pipe even if native libraries write directly to fd 1.
    with os.fdopen(os.dup(1), 'w', encoding='utf-8') as output:
        os.dup2(2, 1)
        try:
            serve(sys.stdin.buffer, output)
        except BrokenPipeError:
            pass
        finally:
            cleanup()
