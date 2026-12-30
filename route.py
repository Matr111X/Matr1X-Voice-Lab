import sys,os,json,subprocess as sp,time,plistlib,socket
from pathlib import Path
MODELS=('large','turbo','deepseek')
def read_keychain(account='deepseek'):
 p=sp.run(['/usr/bin/security','find-generic-password','-s','com.matr1x.voicelab.native','-a',account,'-w'],capture_output=True,text=True,timeout=10)
 return p.stdout.strip() if p.returncode==0 else ''
def read_prefs():
 # 镜像 Lab 应用的 UserDefaults：缺省键回落到与 Session.swift 相同的默认值。
 prefs={'model':'large','form':'t2s','boost':True,'guard':True,'gate':True,'vad':'v2','punct':True,'mode':'off','enabled':True,'rules':[],'diag':False}
 p=sp.run(['/usr/bin/defaults','export','com.matr1x.voicelab.native','-'],capture_output=True,timeout=6)
 if p.returncode!=0:return prefs
 try:d=plistlib.loads(p.stdout)
 except Exception:return prefs
 if not isinstance(d,dict):return prefs
 def b(key):return d.get(key) in (True,1,'1')
 m=d.get('model');prefs['model']=m if m in MODELS else 'large'
 f=d.get('form');prefs['form']=f if f in ('t2s','s2t','text') else 't2s'
 prefs['boost']=b('boost');prefs['guard']=b('guard');prefs['gate']=b('gate')
 v=d.get('vad');prefs['vad']=v if v in ('v1','v2') else 'v2'
 prefs['punct']=b('punct')
 md=d.get('mode');prefs['mode']=md if md in ('off','local','cloud','minimax') else 'off'
 prefs['enabled']=b('enable');prefs['diag']=b('diag')
 r=d.get('rules')
 if isinstance(r,(bytes,bytearray)):
  try:prefs['rules']=json.loads(bytes(r).decode())
  except Exception:prefs['rules']=[]
 return prefs
def apply_rules(text,rules):
 for r in rules:
  if not isinstance(r,dict):continue
  a=r.get('a');b=r.get('b')
  if r.get('on') and a and a!=b and len(text)+text.count(a)*(len(b)-len(a))<=40000:
   text=text.replace(a,b)
 return text
def append_hermes_diag(model,result,prefs=None,final_text='',correction='未触发'):
 try:
  entry={'ts':time.strftime('%H:%M:%S'),'model':model,'seconds':result.get('seconds'),'elapsed':result.get('elapsed'),'language':result.get('language'),'skipped':result.get('skipped'),'correction':correction}
  if result.get('vad'):entry['vad']=result['vad']
  if result.get('no_speech'):entry['no_speech']=result['no_speech']
  if prefs:
   entry['mode']=prefs.get('mode');entry['form']=prefs.get('form')
   entry['rules']=len([r for r in prefs.get('rules',[]) if isinstance(r,dict) and r.get('on')])
  entry['raw']=(result.get('text') or '').strip()
  entry['text']=final_text
  path=Path.home()/'Library/Application Support/Matr1X Voice Lab/hermes-diagnostics.json'
  path.parent.mkdir(parents=True,exist_ok=True)
  entries=[]
  if path.exists():
   try:entries=json.loads(path.read_text())
   except:entries=[]
  entries.append(entry)
  path.write_text(json.dumps(entries[-5:],ensure_ascii=False))
 except Exception:pass
SOCK=str(Path.home()/'Library/Application Support/Matr1X Voice Lab/engine.sock')

def process_blob(blob):
 # 完整链路（转写→字形→标点→规则→纠错→诊断），不清理 worker，供 daemon 常驻复用。
 prefs=read_prefs()
 m=prefs['model']
 os.environ['HF_HUB_OFFLINE']='1'
 import engine
 if not 0<len(blob)<=24000000:return dict(text='')
 if m=='deepseek':
  key=read_keychain()
  if not key:return dict(text='请先在 Matr1X Voice Lab 的「接入设置」中保存 DeepSeek Key。')
  result=engine.dispatch(dict(op='decode',model='deepseek',consent=True,key=key,boost=prefs['boost'],guard=prefs['guard'],gate=prefs['gate'],vad=prefs['vad'],diag=prefs['diag']),blob)
 else:
  result=engine.dispatch(dict(op='decode',model=m,boost=prefs['boost'],guard=prefs['guard'],gate=prefs['gate'],vad=prefs['vad'],diag=prefs['diag']),blob)
 text=(result.get(prefs['form']) or result.get('text') or '').strip()
 if prefs['punct'] and text and len(text)<=4000:
  text=engine.dispatch(dict(op='punct',text=text),b'')['text']
 if prefs['enabled'] and prefs['rules'] and text:
  text=apply_rules(text,prefs['rules'])
 correction='未触发'
 if prefs['mode'] in ('local','cloud','minimax') and text and len(text)<=160:
  import context_lab
  orig=text
  cr=None
  if prefs['mode'] in ('cloud','minimax'):
   key=read_keychain('minimax' if prefs['mode']=='minimax' else 'deepseek')
   if key:cr=context_lab.run(text,prefs['mode'],True,key)
  else:
   cr=context_lab.run(text,'local',False,None)
  if cr:
   text=cr.get('text',text)
   if cr.get('sent') or text!=orig:
    correction='已触发 · '+({'local':'本地 Qwen3','cloud':'DeepSeek','minimax':'MiniMax'}.get(prefs['mode'],prefs['mode']))
 if prefs['diag']:append_hermes_diag(m,result,prefs,text,correction)
 return dict(text=text)

def request_daemon(blob,timeout=150):
 conn=socket.socket(socket.AF_UNIX,socket.SOCK_STREAM)
 conn.settimeout(timeout)
 conn.connect(SOCK)
 try:
  conn.sendall(json.dumps({'op':'transcribe','n':len(blob)}).encode()+b'\n'+blob)
  buf=b''
  while not buf.endswith(b'\n'):
   chunk=conn.recv(65536)
   if not chunk:break
   buf+=chunk
   if len(buf)>2000000:break
  return json.loads(buf) if buf else {}
 finally:
  conn.close()

def spawn_daemon():
 py=sys.executable
 daemon=str(Path(__file__).resolve().parent/'engine_daemon.py')
 sp.Popen([py,'-I','-B',daemon],stdin=sp.DEVNULL,stdout=sp.DEVNULL,stderr=sp.DEVNULL,start_new_session=True)

def transcribe(model,path):
 with open(path,'rb') as f:blob=f.read(24000001)
 if not 0<len(blob)<=24000000:return
 for attempt in range(2):
  try:
   r=request_daemon(blob,timeout=150)
   if r and 'text' in r:
    print(r['text'],flush=True);return
  except Exception:
   if attempt==0:
    spawn_daemon();time.sleep(1)
   else:
    break
 try:
  import engine
  r=process_blob(blob)
  engine.cleanup()
  print(r.get('text',''),flush=True)
 except Exception:
  print('',flush=True)
if __name__=='__main__':
 if len(sys.argv)>1 and sys.argv[1]=='transcribe':transcribe(*sys.argv[2:])
