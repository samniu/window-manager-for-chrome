# 窗口管家 for Chrome 图标：两个叠放的线条窗口，后面蓝色、前面红色（v1.0.1 定稿，你选的固定配色）。
# 工具栏、商店、应用图标都用这一套；只有在插件设置里选了「前面的窗口用账号颜色」，工具栏图标前面的窗口才会换色。
# 32×32 网格，v1.0.2 起铺满整个图标位（不留边）：每个窗口 25×21，圆角 5，线宽 4，实心标题栏 8 高，窗体内部淡色填充；
# 后窗在左上角 (0,0)，前窗在右下角 (7,11)，正好到 32。
# 和插件 background.js 的 drawWindow / glyphImage 保持一致。
import io
import cairosvg
from PIL import Image, ImageChops
BACK = "#5468ff"
FRONT = "#dd2256"
W, H, R, S, T, TINT = 25, 21, 5, 4, 8, 0.3
BACK_XY = (0, 0)
FRONT_XY = (7, 11)
GAP = 2.5
def window(x, y, c):
    h = S / 2
    return f'''<clipPath id="c{x}"><rect x="{x}" y="{y}" width="{W}" height="{H}" rx="{R}"/></clipPath>
<g clip-path="url(#c{x})"><rect x="{x}" y="{y}" width="{W}" height="{H}" fill="{c}" fill-opacity="{TINT}"/>
<rect x="{x}" y="{y}" width="{W}" height="{T}" fill="{c}"/></g>
<rect x="{x+h}" y="{y+h}" width="{W-S}" height="{H-S}" rx="{R-h}" fill="none" stroke="{c}" stroke-width="{S}"/>'''
def glyph(front=FRONT, back=BACK, back_opacity=1, layer=None):
    """整个图形的 SVG 片段（浏览器用，前面窗口四周的空隙用 mask）。
    layer="back" / "gap" / "front" 只给一层，给 raster() 拼 PNG 用：cairosvg 不支持 mask，空隙要自己抠。"""
    fx, fy = FRONT_XY
    op = f' opacity="{back_opacity}"' if back_opacity != 1 else ""
    gap = f'<rect x="{fx-GAP}" y="{fy-GAP}" width="{W+2*GAP}" height="{H+2*GAP}" rx="{R+GAP}"'
    if layer == "back":
        return f'<g{op}>{window(*BACK_XY, back)}</g>'
    if layer == "gap":
        return gap + ' fill="#fff"/>'
    if layer == "front":
        return window(fx, fy, front)
    return f'''<g>
<defs><mask id="m"><rect x="-8" y="-8" width="48" height="48" fill="#fff"/>{gap} fill="#000"/></mask></defs>
<g mask="url(#m)"{op}>{window(*BACK_XY, back)}</g>
{window(fx, fy, front)}
</g>'''

def _png(svg, w, h):
    return Image.open(io.BytesIO(cairosvg.svg2png(bytestring=svg.encode(), output_width=w, output_height=h))).convert("RGBA")

def raster(w, h, viewbox, transform="", **kw):
    """把图形画成透明底 PNG（PIL 图）：后面的窗口先抠掉前窗四周的空隙，再叠上前面的窗口。"""
    def wrap(frag):
        return f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="{viewbox}"><g transform="{transform}">{frag}</g></svg>'
    back = _png(wrap(glyph(layer="back", **kw)), w, h)
    gap = _png(wrap(glyph(layer="gap", **kw)), w, h).getchannel("A")
    front = _png(wrap(glyph(layer="front", **kw)), w, h)
    alpha = ImageChops.multiply(back.getchannel("A"), ImageChops.invert(gap))
    back.putalpha(alpha)
    out = Image.new("RGBA", (w, h))
    out.alpha_composite(back)
    out.alpha_composite(front)
    return out

def toolbar(front=FRONT):
    return f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 32 32">{glyph(front)}</svg>'

APP_BG = '''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024">
<defs><linearGradient id="bg" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#ffffff"/><stop offset="1" stop-color="#eef0f7"/></linearGradient></defs>
<rect x="100" y="100" width="824" height="824" rx="185" fill="url(#bg)"/>
<rect x="100.5" y="100.5" width="823" height="823" rx="184.5" fill="none" stroke="#000" stroke-opacity=".08"/>
</svg>'''
APP_TRANSFORM = "translate(208 208) scale(19)"

def appicon():
    # macOS 应用图标：白色圆角底，图形居中，四周留白。
    return APP_BG.replace("</svg>", f'<g transform="{APP_TRANSFORM}">{glyph()}</g></svg>')

if __name__ == "__main__":
    import sys
    out = sys.argv[1] if len(sys.argv) > 1 else "."
    open(f"{out}/icon.svg", "w").write(toolbar())
    open(f"{out}/appicon.svg", "w").write(appicon())
    for n in (16, 32, 48, 128):
        raster(n, n, "0 0 32 32").save(f"{out}/icon{n}.png")
    app = _png(APP_BG, 1024, 1024)
    app.alpha_composite(raster(1024, 1024, "0 0 1024 1024", APP_TRANSFORM))
    app.save(f"{out}/AppIcon-1024.png")
