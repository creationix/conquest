# Builds assets/harbor_mask.png, which tells shaders/harbor.frag where each
# motion may act on assets/harbor.jpg: red is water, green is cloud, blue is
# banner cloth and the ships that ride the swell. The mask is half the
# picture's size. Coordinates below are pixels of the 1983 by 793 picture.
#
# Run after changing the picture, then look at the preview:
#   uv run --with pillow --with numpy python tv/tool/harbor_mask.py \
#     tv/assets/harbor.jpg tv/assets/harbor_mask.png /tmp/harbor_mask_preview.png
import sys
import numpy as np
from PIL import Image, ImageFilter, ImageDraw

src = Image.open(sys.argv[1]).convert('RGB')
W, H = src.size
a = np.asarray(src).astype(np.float32) / 255
r, g, b = a[..., 0], a[..., 1], a[..., 2]
mx, mn = a.max(-1), a.min(-1)
sat = np.where(mx > 0, (mx - mn) / np.maximum(mx, 1e-6), 0)
lum = 0.3 * r + 0.59 * g + 0.11 * b
ys, xs = np.mgrid[0:H, 0:W]

def poly(points):
    m = Image.new('L', (W, H), 0)
    ImageDraw.Draw(m).polygon(points, fill=255)
    return np.asarray(m) > 0

# Water: teal, or gold glints, inside the sea area, not the ships, not dark rock.
sea = poly([(430, 405), (1240, 400), (1150, 440), (1112, 522), (1210, 552), (1310, 572), (1500, 600), (1983, 600), (1983, 793), (870, 793), (830, 720), (700, 640), (600, 560), (480, 470)])
teal = (g > r * 1.15) & (b > r * 1.05) & (sat > 0.3) & (lum > 0.18 - 0.1 * np.clip((ys - 600) / 80, 0, 1) * np.clip((xs - 860) / 200, 0, 1))
gold = (r > 0.55) & (g > 0.4) & (b < 0.45)
# Sun glints only in the reflection band, so the islands' lit tops stay still.
glints = ((xs > 880) & (ys > 470)) | ((xs > 1110) & (xs < 1240) & (ys > 398))
# Around the ships only teal water moves: sails, hulls and wakes are not teal.
ships = poly([(800, 495), (850, 495), (850, 540), (800, 540)]) | poly([(935, 470), (1035, 470), (1030, 575), (935, 575)]) \
      | poly([(1130, 470), (1345, 470), (1345, 710), (1130, 710)])
islands = poly([(630, 495), (690, 445), (760, 418), (830, 440), (880, 490), (860, 500)]) | poly([(480, 450), (520, 425), (640, 428), (650, 455)]) \
        | poly([(1010, 452), (1040, 425), (1120, 428), (1130, 452)]) | poly([(860, 412), (900, 395), (980, 398), (975, 412)])
water = sea & (teal | (gold & glints & ~ships)) & ~islands

# Clouds: saturated orange and yellow in the sky, away from the castle, sun and mountains.
sky = poly([(560, 0), (1983, 0), (1983, 300), (1880, 330), (1600, 160), (1400, 190), (1380, 300), (1250, 330), (700, 330), (560, 300)])
sun = (xs - 1285) ** 2 + (ys - 258) ** 2 < 95 ** 2
castle = poly([(1385, 340), (1385, 190), (1430, 145), (1510, 95), (1585, 85), (1590, 70), (1705, 70), (1705, 100), (1790, 145), (1900, 160), (1983, 240), (1983, 340)])
cloud = sky & (r > 0.6) & (sat > 0.45) & ~sun & ~castle

# Things that move whole: the banners and pennants (red cloth) and the ships.
red = (r > 0.55) & (g < 0.35) & (b < 0.3) & (r > g * 1.8)
# The big banner flies against teal sky, so its shaded folds, orange stripe and
# dark tail count too. Against the orange sunset only bright red can.
cloth = (r > 0.22) & (r > g * 1.3) & (r > b * 1.4) & (g < 0.62)
# Its tip is a thin dark line curling up to the right: anything there redder
# or darker than the teal sky.
tip = poly([(1748, 50), (1794, 50), (1794, 66), (1748, 66)]) & ((r > g) | (g < 0.36))
# The far right banner's tip is a thin dark curl against the sunset.
tip |= poly([(1840, 170), (1894, 170), (1894, 190), (1840, 190)]) & (lum < 0.45)
flags = (cloth & poly([(1640, 20), (1800, 20), (1800, 75), (1640, 75)])) | tip | red & (poly([(1435, 155), (1510, 155), (1510, 195), (1435, 195)])
               | poly([(1800, 150), (1890, 150), (1890, 198), (1800, 198)]) | poly([(985, 462), (1040, 462), (1040, 494), (985, 494)])
               | poly([(1180, 478), (1350, 478), (1350, 535), (1180, 535)]))
# Only the big ship's hull and lower sails move: the cliff shows between its upper sails.
hulls = poly([(942, 462), (1028, 462), (1028, 575), (942, 575)]) \
      | poly([(1138, 560), (1345, 560), (1345, 640), (1300, 708), (1150, 708), (1135, 640)]) | poly([(803, 498), (848, 498), (848, 540), (803, 540)])
hulls &= ~teal
def grow(m, px):
    return np.asarray(Image.fromarray((m * 255).astype(np.uint8)).filter(ImageFilter.MaxFilter(2 * px + 1))) > 0
movers = grow(flags | hulls, 1)

def soft(m, radius):
    return np.asarray(Image.fromarray((m * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(radius)))

out = np.zeros((H, W, 3), np.uint8)
out[..., 0] = soft(water, 3)
out[..., 1] = soft(cloud, 4)
out[..., 2] = soft(movers, 1)
Image.fromarray(out).resize((W // 2, H // 2), Image.LANCZOS).save(sys.argv[2], optimize=True)
prev = (a * 255 * 0.45).astype(np.uint8)
prev[..., 0] = np.maximum(prev[..., 0], out[..., 1])
prev[..., 2] = np.maximum(prev[..., 2], out[..., 0])
prev[..., 1] = np.maximum(prev[..., 1], out[..., 2])
Image.fromarray(prev).resize((W // 2, H // 2)).save(sys.argv[3])
