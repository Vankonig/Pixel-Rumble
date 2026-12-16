#!/usr/bin/env python3
"""Alpha 0.4 Jump style: corta hojas 4x3, quita magenta, genera skins y b64 en partes."""
import base64, colorsys, io, os, sys
import numpy as np
from PIL import Image

ROOT = os.path.expanduser("~/workspace/game-development/pixel-rumble")
ART = os.path.join(ROOT, "art04")
OUT = os.path.join(ROOT, "PixelRumble")
FRAMES = ["idle","run1","run2","run3","jump","fall","land","dodge","windup","strike","strike2","hurt"]
FIGHTERS = ["caona","quebrantador","pollo","segis","kaito","sazon","pepita","monty"]
# (hue_shift, sat_mult, val_mult) por skin
SKINS = {
 "caona": [(0.06,1.35,1.08),(0.58,1.10,0.82)],
 "quebrantador": [(0.72,1.20,1.05),(0.07,1.45,1.15)],
 "pollo": [(0.10,1.60,1.05),(0.55,1.10,0.95)],
 "segis": [(-0.62,1.25,1.0),(0.08,0.45,1.18)],
 "kaito": [(0.0,0.25,1.35),(-0.45,1.30,1.05)],
 "sazon": [(0.09,1.55,1.06),(0.72,1.15,0.90)],
 "pepita": [(0.10,1.60,1.06),(0.48,1.30,1.05)],
 "monty": [(0.24,0.85,0.92),(0.62,1.55,1.10)],
}

def chroma(img):
    a = np.array(img.convert("RGBA")).astype(np.int16)
    r,g,b = a[...,0],a[...,1],a[...,2]
    # magenta: r y b altos, g bajo
    dist = np.minimum(r,b) - g
    alpha = np.clip(255 - np.maximum(dist-40,0)*4, 0, 255)
    a[...,3] = np.minimum(a[...,3], alpha)
    # despill: baja el canal dominante en bordes semitransparentes
    edge = (a[...,3]>0)&(a[...,3]<255)
    a[...,0] = np.where(edge, np.minimum(r, g+30), r)
    a[...,2] = np.where(edge, np.minimum(b, g+30), b)
    return Image.fromarray(a.astype(np.uint8), "RGBA")

def recolor(img, dh, ds, dv):
    a = np.array(img).astype(np.float32)/255.0
    rgb, alpha = a[...,:3], a[...,3:4]
    mx, mn = rgb.max(2), rgb.min(2)
    # HSV vectorizado simple via matplotlib-free conversion
    import matplotlib.colors as mc
    hsv = mc.rgb_to_hsv(rgb)
    hsv[...,0] = (hsv[...,0]+dh) % 1.0
    hsv[...,1] = np.clip(hsv[...,1]*ds,0,1)
    hsv[...,2] = np.clip(hsv[...,2]*dv,0,1)
    out = np.concatenate([mc.hsv_to_rgb(hsv), alpha],2)
    return Image.fromarray((out*255).astype(np.uint8),"RGBA")

def png_bytes(img, colors=256):
    buf = io.BytesIO()
    img.quantize(colors=colors, method=Image.Quantize.FASTOCTREE).save(buf,"PNG",optimize=True)
    return buf.getvalue()

assets = {}  # nombre -> bytes png

for name in FIGHTERS:
    path = os.path.join(ART, f"{name}-sheet.webp")
    sheet = chroma(Image.open(path))
    W,H = sheet.size
    cells = []
    for i in range(12):
        x0,y0 = (i%4)*W//4, (i//4)*H//3
        cells.append(sheet.crop((x0,y0,(i%4+1)*W//4,(i//4+1)*H//3)))
    # Limpia restos de frames vecinos: conserva componentes grandes.
    from scipy import ndimage
    cleaned=[]
    for c in cells:
        a=np.array(c); mask=a[...,3]>20
        lab,n=ndimage.label(mask)
        if n>1:
            sizes=ndimage.sum(mask,lab,range(1,n+1))
            keep=np.isin(lab, np.where(sizes>=max(200,sizes.max()*0.04))[0]+1)
            a[...,3]=np.where(keep,a[...,3],0)
        cleaned.append(Image.fromarray(a,'RGBA'))
    cells=cleaned
    boxes = [c.getbbox() for c in cells]
    maxw = max(b[2]-b[0] for b in boxes); maxh = max(b[3]-b[1] for b in boxes)
    scale = min(400/maxw, 360/maxh)
    for frame, cell, box in zip(FRAMES, cells, boxes):
        crop = cell.crop(box)
        nw, nh = max(1,int(crop.width*scale)), max(1,int(crop.height*scale))
        crop = crop.resize((nw,nh), Image.LANCZOS)
        canvas = Image.new("RGBA",(420,380),(0,0,0,0))
        canvas.alpha_composite(crop, ((420-nw)//2, 380-nh))
        assets[f"{name}-{frame}"] = png_bytes(canvas)
        for si,(dh,ds,dv) in enumerate(SKINS[name],1):
            assets[f"{name}s{si}-{frame}"] = png_bytes(recolor(canvas,dh,ds,dv))
    print(name, sheet.size, "scale", round(scale,3))

for arena in ["ceiba","farm","mina","cocina"]:
    img = Image.open(os.path.join(ART,f"arena-{arena}04.webp")).convert("RGB")
    img.thumbnail((1280,1280), Image.LANCZOS)
    assets[f"arena-{arena}04"] = png_bytes(img.convert("RGBA"))
    print("arena",arena,img.size)

kuku_path = os.path.join(ART,"kuku.webp")
if os.path.exists(kuku_path):
    img = chroma(Image.open(kuku_path))
    img = img.crop(img.getbbox()); img.thumbnail((220,190), Image.LANCZOS)
    assets["kuku"] = png_bytes(img)
    print("kuku", img.size)

lines = [f"{n} {base64.b64encode(b).decode()}" for n,b in sorted(assets.items())]
total = sum(len(l) for l in lines)
print(f"{len(assets)} assets, {total/1e6:.1f} MB b64")
parts = 4
per = (len(lines)+parts-1)//parts
for i in range(parts):
    chunk = lines[i*per:(i+1)*per]
    with open(os.path.join(OUT,f"art04part-{i:02d}.b64"),"w") as f:
        f.write("\n".join(chunk)+"\n")
    print(f"art04part-{i:02d}.b64 {len(chunk)} assets {sum(len(l) for l in chunk)/1e6:.2f} MB")
