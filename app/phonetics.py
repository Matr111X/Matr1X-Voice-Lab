import re,sys,json,functools
from pathlib import Path
sys.path.append(str(Path(__file__).resolve().parent/'phonetic_deps'))
from pypinyin import lazy_pinyin,Style
TOKEN=re.compile(r"[A-Za-z]+(?:'[A-Za-z]+)*|.",re.S)
DATE=re.compile(r'今天|明天|昨天|前天|后天|上午|下午|晚上|早上|今晚|明早|明年|去年|今年|下周|上周|本周')
LOCK=set('不否无未莫没勿非禁零一二三四五六七八九十百千万亿两幺')
ENG_LOCK=set('not no never none nor without cannot neither nothing nobody don\'t can\'t won\'t one two three four five six seven eight nine ten zero today yesterday tomorrow'.split())
def pairs(s):return {frozenset(x.split('/')) for x in s.split()}
ON=pairs('zh/z ch/c sh/s n/l f/h b/p d/t g/k j/q d/l r/l x/q j/x r/y m/n')
NUC=pairs('an/ang en/eng in/ing ian/iang uan/uang un/ong')
NEAR=pairs('IH/IY UH/UW EH/AE AA/AO AH/ER P/B T/D K/G F/V S/Z SH/ZH TH/DH CH/JH')
def syllables(t):
 return lazy_pinyin(t,style=Style.TONE3,neutral_tone_with_five=True,errors=lambda x:list(x))
def mandarin(a,b):
 x,y=a.rstrip('12345'),b.rstrip('12345')
 if not x or not y or not x.isascii() or not y.isascii():return False
 if x==y:return True
 def split(v):return re.fullmatch(r'(zh|ch|sh|[bpmfdtnlgkhjqxrzcsyw]?)(.*)',v).groups()
 i,f=split(x);j,g=split(y)
 return (f==g and {i,j} in ON) or (i==j and {f,g} in NUC)
@functools.lru_cache(maxsize=1)
def lexicon():
 import cmudict
 return cmudict.dict()
TECH=set('api sdk cpu gpu sql http https json git github python javascript typescript swift docker linux macos cache server client database deepseek whisper openai chatgpt qwen mlx'.split())
def english(a,b):
 if a.lower() in TECH or a.isupper() or any(c.isupper() for c in a[1:]):return None
 a,b=a.lower(),b.lower()
 if a==b or {a,b}&ENG_LOCK:return None
 lex=lexicon()
 for x in lex.get(a,[]):
  for y in lex.get(b,[]):
   if len(x)!=len(y) or re.findall('[012]',''.join(x))!=re.findall('[012]',''.join(y)):continue
   delta=[frozenset((i.rstrip('012'),j.rstrip('012'))) for i,j in zip(x,y) if i!=j]
   if not delta or (len(x)>=3 and len(delta)==1 and delta[0] in NEAR):return (' '.join(x),' '.join(y))
def validate(t,start,end,new):
 old=t[start:end];u=t[:start]+new+t[end:]
 if not old or old==new or DATE.findall(t)!=DATE.findall(u):return None
 if re.fullmatch('[A-Za-z]+',old) and re.fullmatch('[A-Za-z]+',new):
  if re.search("[A-Za-z0-9_'./-]$",t[:start]) or re.match("[A-Za-z0-9_'/-]",t[end:]) or re.match(r'\.[A-Za-z0-9]',t[end:]):return None
  return english(old,new)
 if not re.fullmatch('[一-鿿]{1,8}',old) or not re.fullmatch('[一-鿿]{1,8}',new) or len(old)!=len(new):return None
 diff=[k for k,(x,y) in enumerate(zip(old,new)) if x!=y]
 if diff[-1]-diff[0]>1:return None
 if any(x!=y and (x in LOCK or y in LOCK or x=='别') for x,y in zip(old,new)):return None
 a,b=syllables(t)[start:end],syllables(u)[start:end]
 if len(a)==len(b)==len(old) and all(mandarin(x,y) for x,y in zip(a,b)):return (' '.join(a),' '.join(b))
def apply(t,changes):
 if len(changes)>2:return t,[]
 out=t;records=[];prev=len(t)
 for i,j,new,why in sorted(changes,reverse=True):
  if j>prev:return t,[]
  prev=i;pron=validate(t,i,j,new)
  records.append(dict(old=t[i:j],new=new,reason=why,phonetic=pron))
  if pron:out=out[:i]+new+out[j:]
 return out,records[::-1]
def safe(t,b):
 a=TOKEN.findall(t);z=TOKEN.findall(b)
 if len(a)!=len(z):return t
 changes=[];at=0
 for x,y in zip(a,z):
  if x!=y:
   if changes and changes[-1][1]==at and re.fullmatch('[一-鿿]',x) and re.fullmatch('[一-鿿]',changes[-1][2]):
    i,_,s,_=changes.pop();changes.append((i,at+1,s+y,''))
   else: changes.append((at,at+len(x),y,''))
  at+=len(x)
 return apply(t,changes)[0]
def evaluate(t,raw):
 try:
  items=[]
  for line in raw.strip().splitlines():
   if line.count('|')!=2:continue
   x,y,why=map(str.strip,line.split('|'))
   if x!=y:items.append(dict(old=x,new=y,issue=why))
  if not isinstance(items,list) or len(items)>2:raise ValueError()
  changes=[]
  for item in items:
   x,y,reason=item['old'],item['new'],item['issue']
   if not all(isinstance(s,str) and s.strip() for s in (x,y,reason)) or len(reason)>80 or t.count(x)!=1 or len(y)>40:continue
   i=t.index(x);changes.append((i,i+len(x),y,reason))
  return apply(t,changes)
 except (ValueError,TypeError,KeyError):return t,[]
