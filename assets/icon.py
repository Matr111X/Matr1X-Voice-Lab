#!/usr/bin/env python3
"""Render approved C-80-up12 app and square menu assets with Chrome and Pillow."""
from PIL import Image
import pathlib, shutil, subprocess, sys

HERE = pathlib.Path(__file__).resolve().parent
SRC = HERE / "icon.svg"
ICONSET = HERE / "Lab.iconset"
OUT = HERE / "Lab.icns"
CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"

# iconset entry -> pixel size
ENTRIES = {
    "icon_16x16.png": 16, "icon_16x16@2x.png": 32,
    "icon_32x32.png": 32, "icon_32x32@2x.png": 64,
    "icon_128x128.png": 128, "icon_128x128@2x.png": 256,
    "icon_256x256.png": 256, "icon_256x256@2x.png": 512,
    "icon_512x512.png": 512, "icon_512x512@2x.png": 1024,
}


def raster(svg_text: str, size: int, out_png: pathlib.Path):
    html = HERE / "_stage.html"
    html.write_text(
        '<!doctype html><html><head><style>html,body{margin:0;background:transparent;overflow:hidden}'
        f'svg{{display:block;width:{size}px;height:{size}px}}</style></head><body>{svg_text}</body></html>')
    subprocess.run([CHROME, "--headless=new", "--disable-gpu", "--hide-scrollbars",
                    f"--screenshot={out_png}", f"--window-size={size},{size}",
                    "--default-background-color=00000000", "--force-device-scale-factor=1",
                    html.as_uri()], check=True, capture_output=True)
    html.unlink()


def main():
    ICONSET.mkdir()
    for name in ('icon','menubar'):
        path = ICONSET / (name+'.png')
        raster((HERE/(name+'.svg')).read_text(),1024,path)
        with Image.open(path) as image:
            im=image.convert('RGBA')
        path.unlink()
        assert im.size==(1024,1024) and im.getpixel((0,0))[3]==0
        if name=='icon':
            for filename,size in ENTRIES.items():
                im.resize((size,size), Image.Resampling.LANCZOS).save(ICONSET/filename)
        else:
            mask=im.getchannel('A').resize((44,44),Image.Resampling.LANCZOS)
            assert mask.getextrema()==(0,255)
            white=Image.new('RGBA',(44,44),'white')
            white.putalpha(mask)
            white.save(HERE.parent/'menubar-icon-44.png',dpi=(144,144))
    subprocess.run(['iconutil','-c','icns',str(ICONSET),'-o',str(OUT)],check=True)
    shutil.rmtree(ICONSET)
if __name__=='__main__':main()
