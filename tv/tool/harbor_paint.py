# Grows the orange sunset cloud down behind the far right banner of
# assets/harbor.jpg, so the whole banner waves against orange instead of
# crossing into the grey cloud, and ends its tail before a curl that read as
# a dark ring. Already applied: it runs on the picture as it was before, in
# commit 8943e72.
#   git show 8943e72:tv/assets/harbor.jpg > /tmp/harbor-before.jpg
#   uv run --with pillow --with numpy --with opencv-python-headless \
#     python tv/tool/harbor_paint.py /tmp/harbor-before.jpg tv/assets/harbor.jpg
import sys
import numpy as np
import cv2
from PIL import Image

src = Image.open(sys.argv[1])
a = np.asarray(src.convert('RGB')).astype(np.float32)
H, W, _ = a.shape
ys, xs = np.mgrid[0:H, 0:W].astype(np.float32)
lum = a @ np.array([0.3, 0.59, 0.11], np.float32)

def smooth(v, lo, hi):
    t = np.clip((v - lo) / (hi - lo), 0, 1)
    return t * t * (3 - 2 * t)

# 1. Lift the banner's tail off: inpaint its dark pixels to get the sky behind it.
box = (xs >= 1836) & (xs <= 1892) & (ys >= 172) & (ys <= 190)
tail = (box & (lum < 0.5 * 255)).astype(np.uint8) * 255
tail = cv2.dilate(tail, np.ones((3, 3), np.uint8))
plate = cv2.inpaint(a.astype(np.uint8), tail, 4, cv2.INPAINT_TELEA).astype(np.float32)

# 2. Grow the orange cloud: copy orange from 20 rows up, feathered at the sides
#    and along a softly wavy lower edge.
edge = 192 + 2.5 * np.sin(xs * 0.17) + 1.5 * np.sin(xs * 0.41 + 1)
w = smooth(xs, 1846, 1860) * (1 - smooth(xs, 1896, 1912)) * (1 - smooth(ys, edge - 3, edge + 3)) * (ys >= 170)
w = w[..., None]
shifted = np.roll(plate, 20, axis=0)
grown = plate * (1 - w) + shifted * w

# 3. Lay the banner back on: how much darker each pixel was than the sky behind
#    it says how much banner covers it; unmix its colour and composite.
plum = plate @ np.array([0.3, 0.59, 0.11], np.float32)
alpha = np.clip((plum - lum) / np.maximum(plum - 45, 1), 0, 1) * (tail > 0)
# The tail ends in a tiny curl that reads as a dark ring on orange: end it just before.
alpha *= ~((xs > 1879) | ((xs > 1875) & (ys < 179.5)))
alpha = alpha[..., None]
colour = np.clip((a - plate * (1 - alpha)) / np.maximum(alpha, 0.05), 0, 255)
out = grown * (1 - alpha) + colour * alpha

res = Image.fromarray(np.clip(out + 0.5, 0, 255).astype(np.uint8))
res.save(sys.argv[2], format='JPEG', qtables=src.quantization, subsampling=2)
