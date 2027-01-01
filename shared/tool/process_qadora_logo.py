#!/usr/bin/env python3
"""Qadora logo asset pipeline (single master -> every surface).

Usage: python3 shared/tool/process_qadora_logo.py <source-image>
Source: Mohamed-approved Gemini-enhanced logo (2048x2048 JPEG-in-.png,
white background). Produces, from that one master:
  shared/assets/brand/qadora_logo.png        1024 transparent (app master)
  shared/assets/brand/qadora_logo_512.png    512 transparent (headers)
  shared/assets/brand/qadora_logo_white.png  1024 white background
  shared/assets/brand/qadora_logo.webp       512 WebP q92
  <app>/android/.../mipmap-*/ic_launcher.png legacy launcher 48..192
  <app>/android/.../drawable-*/ic_launcher_foreground.png adaptive fg
  <app>/android/.../mipmap-anydpi-v26/ic_launcher.xml + background color
  <app>/android/.../drawable-xxxhdpi/qadora_splash_logo.png + launch bg
  restaurant/assets/windows/app_icon.ico     multi-size Windows icon
  ../../QADORA_LOGO_ENHANCED.png              2048 transparent deliverable
  ../../QADORA_LOGO_ENHANCED_WHITE.png        2048 white deliverable
Exterior white is flood-filled to alpha (interior white and the red side
triangles are preserved); the logo is centred at 92% for safe padding.
Wording/shape/colours are never redrawn. To swap in a future master,
re-run with the new source and rebuild — no code changes needed.
Windows note: CI regenerates restaurant/windows via `flutter create`, so
the workflow must copy restaurant/assets/windows/app_icon.ico over
windows/runner/resources/app_icon.ico after generation (coordinator step,
.github is outside the apps ownership) and set the installer version.
"""
from PIL import Image, ImageFilter
from collections import deque
import os, subprocess
import sys, pathlib
root=str(pathlib.Path(__file__).resolve().parents[2])
src=sys.argv[1] if len(sys.argv)>1 else '/home/hatch/workspace/user/files/48525_1_pg5r.png'
# Mitchell upscale via ImageMagick (smooth, faithful), mild unsharp + colour
subprocess.run(['convert',src,'/tmp/logo_master_rgb.png'],check=True)  # Gemini 2048 master, no resampling/sharpening
im=Image.open('/tmp/logo_master_rgb.png').convert('RGB')
W,H=im.size; px=im.load()
# Exterior flood-fill alpha: near-white low-saturation connected to border -> transparent.
# Interior white (inside purple ring) is NOT connected to border, stays opaque. Red ribbons preserved.
def is_bg(r,g,b):
    return min(r,g,b)>240 and (max(r,g,b)-min(r,g,b))<20
visited=bytearray(W*H); q=deque()
for x in range(W):
    for y in (0,H-1):
        if is_bg(*px[x,y]) and not visited[y*W+x]: visited[y*W+x]=1; q.append((x,y))
for y in range(H):
    for x in (0,W-1):
        if is_bg(*px[x,y]) and not visited[y*W+x]: visited[y*W+x]=1; q.append((x,y))
while q:
    x,y=q.popleft()
    for nx,ny in ((x+1,y),(x-1,y),(x,y+1),(x,y-1)):
        if 0<=nx<W and 0<=ny<H and not visited[ny*W+nx] and is_bg(*px[nx,ny]):
            visited[ny*W+nx]=1; q.append((nx,ny))
alpha=Image.new('L',(W,H),255); ap=alpha.load()
for y in range(H):
    row=y*W
    for x in range(W):
        if visited[row+x]: ap[x,y]=0
alpha=alpha.filter(ImageFilter.GaussianBlur(1.0))  # feather edge
rgba=im.convert('RGBA'); rgba.putalpha(alpha)
# Safe padding: logo at 94% centred on 1024 canvas (source ribbons touch edges)
def padded(img,size,frac=0.94,bg=None):
    canvas=Image.new('RGBA',(size,size),bg if bg else (0,0,0,0))
    inner=int(size*frac)
    resized=img.resize((inner,inner),Image.LANCZOS)
    canvas.alpha_composite(resized,((size-inner)//2,(size-inner)//2))
    return canvas
master2048=padded(rgba,2048,0.92)
master=master2048.resize((1024,1024),Image.LANCZOS)
white=Image.new('RGBA',(1024,1024),(255,255,255,255)); white.alpha_composite(master)
os.makedirs(f'{root}/shared/assets/brand',exist_ok=True)
master.save(f'{root}/shared/assets/brand/qadora_logo.png',optimize=True)
white.convert('RGB').save(f'{root}/shared/assets/brand/qadora_logo_white.png',optimize=True)
master.resize((512,512),Image.LANCZOS).save(f'{root}/shared/assets/brand/qadora_logo_512.png',optimize=True)
master.resize((512,512),Image.LANCZOS).save(f'{root}/shared/assets/brand/qadora_logo.webp',quality=92,method=6)
master2048.save(f'{root}/../QADORA_LOGO_ENHANCED.png',optimize=True)
white2048=Image.new('RGBA',(2048,2048),(255,255,255,255)); white2048.alpha_composite(master2048); white2048.convert('RGB').save(f'{root}/../QADORA_LOGO_ENHANCED_WHITE.png',optimize=True)
# Android launcher legacy + adaptive foreground + splash for 3 apps
dens={'mdpi':48,'hdpi':72,'xhdpi':96,'xxhdpi':144,'xxxhdpi':192}
fgdens={'mdpi':108,'hdpi':162,'xhdpi':216,'xxhdpi':324,'xxxhdpi':432}
for app in ('customer','restaurant','courier'):
    base=f'{root}/{app}/android/app/src/main/res'
    for d,s in dens.items():
        # legacy icon on white disc bg so transparent corners don't look broken
        icon=Image.new('RGBA',(s,s),(255,255,255,255))
        icon.alpha_composite(master.resize((s,s),Image.LANCZOS))
        icon.save(f'{base}/mipmap-{d}/ic_launcher.png',optimize=True)
    for d,s in fgdens.items():
        os.makedirs(f'{base}/drawable-{d}',exist_ok=True)
        # adaptive foreground: logo inside 66% safe zone
        fg=padded(master,s,0.72)
        fg.save(f'{base}/drawable-{d}/ic_launcher_foreground.png',optimize=True)
    os.makedirs(f'{base}/mipmap-anydpi-v26',exist_ok=True)
    with open(f'{base}/mipmap-anydpi-v26/ic_launcher.xml','w') as f:
        f.write('<?xml version="1.0" encoding="utf-8"?>\n<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n    <background android:drawable="@color/ic_launcher_background" />\n    <foreground android:drawable="@drawable/ic_launcher_foreground" />\n</adaptive-icon>\n')
    os.makedirs(f'{base}/values',exist_ok=True)
    with open(f'{base}/values/ic_launcher_colors.xml','w') as f:
        f.write('<?xml version="1.0" encoding="utf-8"?>\n<resources>\n    <color name="ic_launcher_background">#342F50</color>\n</resources>\n')
    # splash logo xxxhdpi + launch backgrounds
    master.resize((512,512),Image.LANCZOS).save(f'{base}/drawable-xxxhdpi/qadora_splash_logo.png',optimize=True)
    for folder in ('drawable','drawable-v21'):
        with open(f'{base}/{folder}/launch_background.xml','w') as f:
            f.write('<?xml version="1.0" encoding="utf-8"?>\n<layer-list xmlns:android="http://schemas.android.com/apk/res/android">\n    <item android:drawable="@color/ic_launcher_background" />\n    <item>\n        <bitmap android:gravity="center" android:src="@drawable/qadora_splash_logo" />\n    </item>\n</layer-list>\n')
# Windows ICO (restaurant; no windows/ platform dir in repo yet)
os.makedirs(f'{root}/restaurant/assets/windows',exist_ok=True)
ico_base=Image.new('RGBA',(256,256),(255,255,255,255)); ico_base.alpha_composite(master.resize((256,256),Image.LANCZOS))
ico_base.save(f'{root}/restaurant/assets/windows/app_icon.ico',sizes=[(16,16),(24,24),(32,32),(48,48),(64,64),(128,128),(256,256)])
print('done')
