#!/usr/bin/env python3
"""Qadora logo pack pipeline (Gemini pack -> every app surface).

Usage: python3 shared/tool/process_qadora_logo.py [pack-dir]
Default pack dir: ~/workspace/qadora-logo-pack-gemini

The pack is the source of truth (transparent alpha + spelling verified by
the coordinator). This script only resizes/optimises copies — it never
redraws wording, shape, or colours, and never bundles 2048 masters in APKs:
  shared/assets/brand/qadora_logo_512.png     512 header logo (bundled)
  restaurant/assets/brand/qadora_receipt_logo_256.png  receipt preview
  <app>/android/.../mipmap-*/ic_launcher.png           legacy launcher
  <app>/android/.../drawable-*/ic_launcher_foreground  adaptive fg (66% safe)
  <app>/android/.../drawable-*/ic_launcher_background  adaptive bg
  <app>/android/.../drawable-*/ic_launcher_monochrome  themed icon
  <app>/android/.../drawable-*/ic_stat_qadora.png      notification icon
  <app>/android/.../drawable-xxxhdpi/qadora_splash_logo.png  splash (512)
  restaurant/assets/windows/app_icon.ico               Windows icon
  ../../QADORA_LOGO_ENHANCED{,_WHITE}.png              2048 deliverables
  ../../QADORA_ICON_PREVIEW.png                        masks/preview sheet
Windows note: CI regenerates restaurant/windows via `flutter create`, so
the workflow must copy restaurant/assets/windows/app_icon.ico over
windows/runner/resources/app_icon.ico after generation (coordinator step).
"""
import os
import pathlib
import sys

from PIL import Image, ImageDraw, ImageFont

root = pathlib.Path(__file__).resolve().parents[2]
pack = pathlib.Path(
    sys.argv[1] if len(sys.argv) > 1
    else os.path.expanduser('~/workspace/qadora-logo-pack-gemini')
)


def load(name):
    return Image.open(pack / name).convert('RGBA')


def save(img, path):
    path = pathlib.Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    img.save(path, optimize=True)
    print(path.relative_to(root.parent), img.size, path.stat().st_size)


master = load('qadora-logo-master-transparent.png')
master_white = load('qadora-logo-master-white.png')
app_icon = load('qadora-app-icon-1024.png')
adaptive_fg = load('qadora-adaptive-foreground-1024.png')
adaptive_bg = load('qadora-adaptive-background-1024.png')
monochrome = load('qadora-monochrome-icon-1024.png')
notification = load('qadora-notification-icon-512.png')
receipt = load('qadora-receipt-logo-1024.png')
splash = load('qadora-splash-logo-2048.png')
windows_icon = load('qadora-windows-icon-1024.png')

save(master.resize((512, 512), Image.LANCZOS),
     root / 'shared/assets/brand/qadora_logo_512.png')
for stale in ('qadora_logo.png', 'qadora_logo_white.png', 'qadora_logo.webp'):
    p = root / 'shared/assets/brand' / stale
    if p.exists():
        p.unlink()
        print('removed stale', p.relative_to(root.parent))

save(receipt.resize((256, 256), Image.LANCZOS),
     root / 'restaurant/assets/brand/qadora_receipt_logo_256.png')

dens = {'mdpi': 48, 'hdpi': 72, 'xhdpi': 96, 'xxhdpi': 144, 'xxxhdpi': 192}
fgdens = {'mdpi': 108, 'hdpi': 162, 'xhdpi': 216, 'xxhdpi': 324, 'xxxhdpi': 432}
statdens = {'mdpi': 24, 'hdpi': 36, 'xhdpi': 48, 'xxhdpi': 72, 'xxxhdpi': 96}

for app in ('customer', 'restaurant', 'courier'):
    base = root / app / 'android/app/src/main/res'
    for d, s in dens.items():
        save(app_icon.resize((s, s), Image.LANCZOS),
             base / f'mipmap-{d}/ic_launcher.png')
    for d, s in fgdens.items():
        save(adaptive_fg.resize((s, s), Image.LANCZOS),
             base / f'drawable-{d}/ic_launcher_foreground.png')
        save(adaptive_bg.resize((s, s), Image.LANCZOS),
             base / f'drawable-{d}/ic_launcher_background.png')
        save(monochrome.resize((s, s), Image.LANCZOS),
             base / f'drawable-{d}/ic_launcher_monochrome.png')
    for d, s in statdens.items():
        save(notification.resize((s, s), Image.LANCZOS),
             base / f'drawable-{d}/ic_stat_qadora.png')
    (base / 'mipmap-anydpi-v26').mkdir(parents=True, exist_ok=True)
    (base / 'mipmap-anydpi-v26/ic_launcher.xml').write_text(
        '<?xml version="1.0" encoding="utf-8"?>\n'
        '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
        '    <background android:drawable="@drawable/ic_launcher_background" />\n'
        '    <foreground android:drawable="@drawable/ic_launcher_foreground" />\n'
        '    <monochrome android:drawable="@drawable/ic_launcher_monochrome" />\n'
        '</adaptive-icon>\n')
    (base / 'values').mkdir(parents=True, exist_ok=True)
    (base / 'values/ic_launcher_colors.xml').write_text(
        '<?xml version="1.0" encoding="utf-8"?>\n<resources>\n'
        '    <color name="ic_launcher_background">#FFFFFF</color>\n'
        '</resources>\n')
    save(splash.resize((512, 512), Image.LANCZOS),
         base / 'drawable-xxxhdpi/qadora_splash_logo.png')
    for folder in ('drawable', 'drawable-v21'):
        (base / folder).mkdir(parents=True, exist_ok=True)
        (base / folder / 'launch_background.xml').write_text(
            '<?xml version="1.0" encoding="utf-8"?>\n'
            '<layer-list xmlns:android="http://schemas.android.com/apk/res/android">\n'
            '    <item android:drawable="@color/ic_launcher_background" />\n'
            '    <item>\n'
            '        <bitmap android:gravity="center" android:src="@drawable/qadora_splash_logo" />\n'
            '    </item>\n</layer-list>\n')

ico_path = root / 'restaurant/assets/windows/app_icon.ico'
ico_path.parent.mkdir(parents=True, exist_ok=True)
windows_icon.resize((256, 256), Image.LANCZOS).save(
    ico_path,
    sizes=[(16, 16), (24, 24), (32, 32), (48, 48), (64, 64),
           (128, 128), (256, 256)])
print(ico_path.relative_to(root.parent), ico_path.stat().st_size)

for src, name in ((master, 'QADORA_LOGO_ENHANCED.png'),
                  (master_white, 'QADORA_LOGO_ENHANCED_WHITE.png')):
    save(src, root.parent / name)


def masked(img, size, shape):
    img = img.resize((size, size), Image.LANCZOS)
    mask = Image.new('L', (size, size), 0)
    d = ImageDraw.Draw(mask)
    if shape == 'circle':
        d.ellipse((0, 0, size - 1, size - 1), fill=255)
    elif shape == 'squircle':
        d.rounded_rectangle((0, 0, size - 1, size - 1),
                            radius=int(size * 0.28), fill=255)
    else:
        d.rounded_rectangle((0, 0, size - 1, size - 1),
                            radius=int(size * 0.18), fill=255)
    out = Image.new('RGBA', (size, size), (0, 0, 0, 0))
    out.paste(img, (0, 0), mask)
    return out


def adaptive_composite(size):
    canvas = adaptive_bg.resize((size, size), Image.LANCZOS)
    canvas.alpha_composite(adaptive_fg.resize((size, size), Image.LANCZOS))
    return canvas


def on_bg(img, size, color):
    return Image.alpha_composite(
        Image.new('RGBA', (size, size), color),
        img.resize((size, size), Image.LANCZOS))


cell, label_h, cols = 300, 44, 4
tiles = [
    ('App icon', masked(app_icon, cell, 'rounded')),
    ('Circle mask', masked(app_icon, cell, 'circle')),
    ('Adaptive (fg+bg)', masked(adaptive_composite(cell), cell, 'squircle')),
    ('Adaptive circle', masked(adaptive_composite(cell), cell, 'circle')),
    ('Monochrome',
     masked(on_bg(monochrome, 1024, (232, 222, 248, 255)), cell, 'squircle')),
    ('Notification',
     masked(on_bg(notification, 512, (36, 20, 61, 255)), cell, 'rounded')),
    ('Splash logo',
     masked(on_bg(splash, 2048, (255, 255, 255, 255)), cell, 'rounded')),
    ('Receipt logo',
     masked(on_bg(receipt, 1024, (255, 255, 255, 255)), cell, 'rounded')),
    ('Header on purple',
     masked(on_bg(master, 2048, (52, 47, 80, 255)), cell, 'rounded')),
    ('Master',
     masked(on_bg(master, 2048, (240, 240, 240, 255)), cell, 'rounded')),
    ('Windows icon', masked(windows_icon, cell, 'rounded')),
    ('Social avatar',
     masked(load('qadora-social-avatar-1024.png'), cell, 'circle')),
]
rows = (len(tiles) + cols - 1) // cols
sheet = Image.new('RGBA', (cols * cell, rows * (cell + label_h)),
                  (247, 246, 250, 255))
draw = ImageDraw.Draw(sheet)
try:
    font = ImageFont.truetype(
        '/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf', 26)
except Exception:
    font = ImageFont.load_default()
for i, (label, tile) in enumerate(tiles):
    x = (i % cols) * cell
    y = (i // cols) * (cell + label_h)
    sheet.alpha_composite(tile, (x, y))
    draw.text((x + cell // 2, y + cell + label_h // 2), label,
              fill=(27, 19, 41, 255), font=font, anchor='mm')
save(sheet, root.parent / 'QADORA_ICON_PREVIEW.png')
print('done')
