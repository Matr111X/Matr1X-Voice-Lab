"""Local CT-Transformer punctuation. Preserve input spans, including mixed-language identifiers."""
import re,threading
from pathlib import Path
import numpy as np
import onnxruntime as ort
from script_forms import simplified
def _models_root():
    ext=Path.home()/'Library/Application Support/Matr1X Voice Lab'
    return ext if (ext/'models').is_dir() or (ext/'qwen').is_dir() else Path(__file__).parent
opts=ort.SessionOptions();opts.intra_op_num_threads=2;opts.inter_op_num_threads=1
session=ort.InferenceSession(str(_models_root()/'punct/model.onnx'),opts,providers=['CPUExecutionProvider'])
meta=session.get_modelmeta().custom_metadata_map
vocab={t:i for i,t in enumerate(meta['tokens'].split('|'))};unk=vocab[meta['unk_symbol']];del meta
lock=threading.Lock()
TOKEN=re.compile(r'''https?://[!-~]+|[\w.+-]+@[\w.-]+\.[A-Za-z]+|[A-Za-z0-9_]+(?:[.'’:/@+-][A-Za-z0-9_]+)*|[\u3400-\u9fff]''',re.ASCII)
HAN=re.compile('[\u3400-\u9fff]')
def restore(t):
    words=list(TOKEN.finditer(t))
    if not words:return t
    zh=bool(HAN.search(t));marks=('','','，','。','？','、') if zh else ('','',',','.','?',',')
    ids=[vocab.get(simplified.convert(w[0]).lower(),unk) for w in words]
    pred=[]
    with lock:
        for start in range(0,len(ids),144):
            left=max(0,start-24);chunk=ids[left:start+168]
            scores=session.run(None,{'inputs':np.array([chunk],np.int32),'text_lengths':np.array([len(chunk)],np.int32)})[0]
            pred.extend(scores[0].argmax(-1)[start-left:start-left+144].tolist())
    out=[];cursor=0
    for i,w in enumerate(words):
        final=i==len(words)-1
        gap=t[w.end():len(t) if final else words[i+1].start()]
        mark=marks[pred[i]]
        if final and mark!=marks[4]:mark=marks[3]
        if final and re.search(r'(?:吗|嗎|呢|么|麼|是不是|对不对|好不好|行不行|可以不可以|有没有|有沒有)\s*$',t) and not t.rstrip().endswith(('这么','那么','怎麼','這麼','那麼','什么','什麼')):mark='？'
        if gap.strip() or '\n' in gap or w[0].startswith(('http://','https://')) or (not final and gap and not HAN.search(w[0]+words[i+1][0]) and zh):mark=''
        out.append(t[cursor:w.end()]);out.append(mark);cursor=w.end()
    return ''.join(out)+t[cursor:]
