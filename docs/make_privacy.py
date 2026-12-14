"""从 docs/privacy-policy.html 生成插件自带的 extension/privacy.html（图标用 assets/icon/gen.py 的最新图形）。
用法：python3 docs/make_privacy.py
公开发布用的就是 docs/privacy-policy.html 本身（单个文件，不依赖别的文件）。"""
import re, sys, pathlib
root = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(root / "assets/icon"))
import gen
src = root / "docs/privacy-policy.html"
html = src.read_text()
svg = f'<svg viewBox="0 0 32 32" aria-hidden="true">{gen.glyph()}</svg>'
html = re.sub(r'<svg viewBox="0 0 32 32" aria-hidden="true">.*?</svg>', lambda m: svg, html, count=1, flags=re.S)
src.write_text(html)
(root / "extension/privacy.html").write_text(html)
print("ok")
