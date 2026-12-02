# Per frame: Now hairline x, lead reset x (pink vertical rise), lead right-end y, all in points.
import sys, os, numpy as np
from PIL import Image
d = sys.argv[1]
files = sorted(f for f in os.listdir(d) if f.endswith('.png'))
dark = len(sys.argv) > 2 and sys.argv[2] == 'dark'
for f in files:
    im = np.asarray(Image.open(os.path.join(d, f)).convert('RGB')).astype(int)
    s = im.shape[1] / 402.0
    y0, y1, x0, x1 = int(195*s), int(460*s), int(24*s), int(345*s)
    reg = im[y0:y1, x0:x1]
    r, g, b = reg[..., 0], reg[..., 1], reg[..., 2]
    pink = (r - g > 60) & (r > 120)
    bg = np.median(reg.reshape(-1, 3), axis=0)
    diff = np.abs(reg - bg).max(axis=2)
    grey = (np.abs(r - g) < 12) & (np.abs(g - b) < 12) & (diff > 25)
    gcol = grey.sum(axis=0)
    hx = int(np.argmax(gcol)); hcount = int(gcol[hx])
    pcol = pink.sum(axis=0)
    px = int(np.argmax(pcol)) if pcol.max() > 0 else -1
    # rightmost pink column and its lowest pink y
    cols = np.where(pcol > 0)[0]
    if len(cols):
        rc = cols.max(); ys = np.where(pink[:, rc])[0]; endy = (ys.max() + y0) / s; rx = (rc + x0) / s
    else:
        endy = rx = float('nan')
    print(f"{f[1:-4]}  now_x {(hx+x0)/s:6.1f} (n{hcount:3d})  reset_x {(px+x0)/s:6.1f} (n{int(pcol.max()):3d})  d {(px-hx)/s:6.1f}  lead_end ({rx:5.1f},{endy:5.1f})")
