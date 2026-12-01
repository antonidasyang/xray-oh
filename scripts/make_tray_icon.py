"""Draws the tray (status bar) glyph: the app icon's woven "X" and its light ray
as one flat colour on transparency, in white and black, 48x48.

Usage (needs Pillow):  python3 scripts/make_tray_icon.py entry/src/main/resources/rawfile
Writes tray_white.png and tray_black.png there, and a preview to the optional
second argument (default ./tray_preview.png)."""
import sys
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageFilter

SIZE, SS = 48, 8
N = SIZE * SS
OUT = Path(sys.argv[1])


def stroke(p0, p1, width):
    m = Image.new("L", (N, N), 0)
    d = ImageDraw.Draw(m)
    d.line([p0, p1], fill=255, width=width)
    r = width // 2
    for x, y in (p0, p1):
        d.ellipse([x - r, y - r, x + r, y + r], fill=255)
    return m


u = N / SIZE
a, b, w = int(9 * u), int(39 * u), int(7.5 * u)
front = stroke((a, a), (b, b), w)
back = stroke((b, a), (a, b), w)
back = ImageChops.subtract(back, front.filter(ImageFilter.MaxFilter(int(3 * u) | 1)))
glyph = ImageChops.lighter(front, back)
# The ray: a thin bar through the crossing, cut out of the X so it stays visible.
c = N // 2
ray = Image.new("L", (N, N), 0)
ImageDraw.Draw(ray).rounded_rectangle([int(2 * u), c - int(1 * u), N - int(2 * u), c + int(1 * u)],
                                      radius=int(1 * u), fill=255)
gap = ray.filter(ImageFilter.MaxFilter(int(3 * u) | 1))
glyph = ImageChops.lighter(ImageChops.subtract(glyph, gap), ray)
alpha = glyph.resize((SIZE, SIZE), Image.LANCZOS)

for name, rgb in (("tray_white.png", (255, 255, 255)), ("tray_black.png", (20, 20, 22))):
    img = Image.new("RGBA", (SIZE, SIZE), rgb + (0,))
    img.putalpha(alpha)
    img.save(OUT / name)

prev = Image.new("RGB", (SIZE * 8, SIZE * 4), (32, 33, 36))
ImageDraw.Draw(prev).rectangle([SIZE * 4, 0, SIZE * 8, SIZE * 4], fill=(236, 238, 241))
for i, (name, x) in enumerate((("tray_white.png", 0), ("tray_black.png", SIZE * 4))):
    im = Image.open(OUT / name)
    big = im.resize((SIZE * 3, SIZE * 3), Image.NEAREST)
    prev.paste(big, (x + 8, 8), big)
    small = im.resize((24, 24), Image.LANCZOS)
    prev.paste(small, (x + SIZE * 3 + 16, SIZE * 3 - 24), small)
prev.save(sys.argv[2] if len(sys.argv) > 2 else "tray_preview.png")
print("ok")
