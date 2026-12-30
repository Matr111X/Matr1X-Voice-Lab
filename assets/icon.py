#!/usr/bin/env python3
"""Matr1X Voice Lab app icon.

Graphite squircle, approved M1X master mark (5° lean, D-style 1) in champagne gold,
with a five-bar 5°-slanted equaliser underneath — the "voice" cue in the mark's own
angle language. Master is icon.svg (1024); this script rasterises it at every
iconset size straight from the vector (Chrome headless) and wraps it with iconutil.

    python3 icon.py            # rewrite Lab.icns (next to icon.svg)
"""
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
    svg_text = SRC.read_text()
    shutil.rmtree(ICONSET, ignore_errors=True)
    ICONSET.mkdir(parents=True)
    for name, size in ENTRIES.items():
        raster(svg_text, size, ICONSET / name)
    subprocess.run(["iconutil", "-c", "icns", str(ICONSET), "-o", str(OUT)], check=True)
    shutil.rmtree(ICONSET, ignore_errors=True)
    print("icon ok:", OUT, OUT.stat().st_size)


if __name__ == "__main__":
    main()
