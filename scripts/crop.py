#!/usr/bin/env python3
"""crop.py IN.png OUT.png x0 y0 x1 y1   (VM logical coords; capture is 2x). Output downscaled to max 1500px wide."""
import sys
from PIL import Image
i=Image.open(sys.argv[1]).convert('RGB'); x0,y0,x1,y1=[int(float(v)*2) for v in sys.argv[3:7]]
c=i.crop((x0,y0,x1,y1)); 
if c.width>1500: c=c.resize((1500,int(c.height*1500/c.width)),Image.LANCZOS)
c.save(sys.argv[2])
