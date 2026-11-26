#!/usr/bin/env python3
"""pixeldiff.py REAL.png MINE.png OUT_PREFIX [--regions name:x0,y0,x1,y1 ...]
Compares a real-Access capture with this app's render (both 2x, same logical window size, e.g. 1488x898).
Prints mean absolute difference and the share of pixels that differ by more than 16/255 per region, and writes
OUT_PREFIX_diff.png (heat-map) and OUT_PREFIX_side.png (real | mine | diff). Coordinates are logical px."""
import sys, json
from PIL import Image, ImageChops
import numpy as np
real = Image.open(sys.argv[1]).convert('RGB'); mine = Image.open(sys.argv[2]).convert('RGB')
out = sys.argv[3]
if mine.size != real.size: mine = mine.resize(real.size, Image.LANCZOS)
a = np.asarray(real, dtype=np.int16); b = np.asarray(mine, dtype=np.int16)
d = np.abs(a - b).mean(axis=2)
regions = {"titlebar": (0,0,1488,38), "tabstrip": (0,38,1488,78), "ribbon": (0,78,1488,196), "navpane": (0,196,332,826), "workspace": (332,196,1488,826), "statusbar": (0,826,1488,856), "all": (0,0,1488,856)}
for r in sys.argv[4:]:
    n, c = r.split(':'); regions[n] = tuple(int(v) for v in c.split(','))
res = {}
for n, (x0,y0,x1,y1) in regions.items():
    reg = d[y0*2:y1*2, x0*2:x1*2]
    res[n] = {"mean_abs_diff": round(float(reg.mean()), 2), "pct_pixels_differing": round(float((reg > 16).mean() * 100), 1)}
print(json.dumps(res, indent=1))
heat = Image.fromarray(np.clip(d * 4, 0, 255).astype('uint8'))
heat.save(out + "_diff.png")
w, h = real.size; s = 0.5
side = Image.new('RGB', (int(w*s)*3 + 20, int(h*s)), 'white')
for i, im in enumerate([real, mine, heat.convert('RGB')]): side.paste(im.resize((int(w*s), int(h*s))), (i*(int(w*s)+10), 0))
side.save(out + "_side.png")
