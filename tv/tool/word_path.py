# Prints a word in a font as one SVG path, 1 unit = 1 em, baseline at y 0, for tool/brand.cjs.
# uv run --with fonttools python tool/word_path.py <font.ttf> <word> <letter spacing in em>
import sys
from fontTools.ttLib import TTFont
from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.pens.transformPen import TransformPen
font = TTFont(sys.argv[1])
upm = font['head'].unitsPerEm
cmap, gs, hmtx = font.getBestCmap(), font.getGlyphSet(), font['hmtx']
spacing = float(sys.argv[3]) * upm
x, out = 0, []
for ch in sys.argv[2]:
    g = cmap[ord(ch)]
    pen = SVGPathPen(gs, ntos=lambda v: f'{v:.4g}')
    gs[g].draw(TransformPen(pen, (1 / upm, 0, 0, -1 / upm, x / upm, 0)))
    out.append(pen.getCommands())
    x += hmtx[g][0] + spacing
print(f'{(x - spacing) / upm:.4f}')
print(''.join(out))
