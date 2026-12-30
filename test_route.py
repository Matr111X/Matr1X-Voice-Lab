import os,subprocess as sp,sys,json,tempfile
from pathlib import Path
with tempfile.TemporaryDirectory() as d:
 os.environ['HERMES_HOME']=d
 def cli(*a):return sp.check_output([Path.home()/'.local/bin/hermes','config',*a],text=True).strip()
 assert Path(cli('path')).parent.resolve()==Path(d).resolve()
 cli('set','stt.provider','matr1xvoice')
 def run(action,model='large'):return json.loads(sp.check_output([sys.executable,'-I','-B','route.py',action,model],text=True))
 def cmd():return cli('get','stt.providers.matr1xvoicelab.command')
 assert not run('status')['on']
 assert run('on','large')['on'] and cli('get','stt.provider')=='matr1xvoicelab'
 assert 'transcribe' in cmd() and ' large' in cmd()
 assert run('on','turbo')['on'] and ' turbo' in cmd() and cli('get','stt.provider')=='matr1xvoicelab'
 assert run('on','deepseek')['on'] and ' deepseek' in cmd()
 assert 'DeepSeek' in run('status','deepseek')['note']
 assert not run('off')['on'] and cli('get','stt.provider')=='matr1xvoice'
 print('model-follow + deepseek route OK')
