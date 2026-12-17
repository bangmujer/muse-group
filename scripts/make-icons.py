"""Buat semua ikon platform dari gambar logo yang sama.

Ikon biner tidak ikut ter-commit (push snapshot hanya teks),
jadi workflow Actions menjalankan skrip ini sebelum build.
Butuh Pillow: pip install pillow
"""
from PIL import Image, ImageDraw
import pathlib

S = 1024
img = Image.new('RGB', (S, S), (27, 42, 107))
d = ImageDraw.Draw(img, 'RGBA')
for y in range(S):
    for x in range(0, S, 8):
        t = (x + y) / (2 * S)
        d.rectangle([x, y, x + 8, y], fill=(
            int(27 + (8 - 27) * t),
            int(42 + (145 - 42) * t),
            int(107 + (178 - 107) * t)))

def bubble(cx, cy, r, alpha):
    d.ellipse([cx - r, cy - r, cx + r, cy + r],
              fill=(255, 255, 255, alpha))
    d.ellipse([cx - 34, cy - 34, cx + 34, cy + 34],
              fill=(30, 27, 75, 255))

bubble(512, 350, 175, 235)
bubble(345, 610, 175, 185)
bubble(679, 610, 175, 210)
d.ellipse([460, 493, 564, 597], fill=(251, 191, 36, 255))
d.polygon([(512, 455), (535, 522), (602, 545), (535, 568),
           (512, 635), (489, 568), (422, 545), (489, 522)],
          fill=(255, 247, 237, 255))
mask = Image.new('L', (S, S), 0)
ImageDraw.Draw(mask).rounded_rectangle([0, 0, S, S], 230, fill=255)
out = Image.new('RGBA', (S, S), (0, 0, 0, 0))
out.paste(img, (0, 0), mask)

root = pathlib.Path(__file__).resolve().parent.parent
def save(rel, size=None):
    p = root / rel
    p.parent.mkdir(parents=True, exist_ok=True)
    (out.resize((size, size)) if size else out).save(p)

save('assets/logo.png')
save('apps/ios/MuseGroup/Assets.xcassets/'
     'AppIcon.appiconset/icon-1024.png')
for name, size in [('mdpi', 48), ('hdpi', 72), ('xhdpi', 96),
                   ('xxhdpi', 144), ('xxxhdpi', 192)]:
    save(f'apps/android/app/src/main/res/mipmap-{name}/'
         'ic_launcher.png', size)
for platform in ('macos', 'windows'):
    base = f'apps/{platform}/src-tauri/icons'
    save(f'{base}/icon.png')
    save(f'{base}/128x128.png', 128)
    save(f'{base}/32x32.png', 32)
ico = root / 'apps/windows/src-tauri/icons/icon.ico'
out.save(ico, sizes=[(256, 256), (128, 128), (64, 64),
                     (48, 48), (32, 32), (16, 16)])
out.save(root / 'apps/macos/src-tauri/icons/icon.icns')
print('ikon dibuat')
