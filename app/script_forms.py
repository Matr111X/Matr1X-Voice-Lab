import sys
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parent/'script_deps'))
from opencc import OpenCC
simplified,traditional=OpenCC('t2s'),OpenCC('s2t')

def forms(text):
    return dict(text=text,t2s=simplified.convert(text),s2t=traditional.convert(text))
