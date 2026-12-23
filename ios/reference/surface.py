"""The painted look (flat paint, brush relief, weave) as the app draws it, for the previews of the built-in pictures."""
import os
import numpy as np
from PIL import Image
import daubly_ref as d, render
ASSETS = os.path.join(d.HERE, "../../design/assets")
S = dict(raw=(0.50, 0.50), painted=(0.30, 0.25), stroke=(0.62, 0.46))
def tile(name, w, h, scale=1.0, flip=False):
    im = Image.open(f"{ASSETS}/{name}.png").convert("RGBA").split()[3]
    if scale != 1: im = im.resize((int(512 * scale),) * 2, Image.LANCZOS)
    a = np.asarray(im, np.float32) / 255; a = a[:, ::-1] if flip else a
    return np.tile(a, (h // a.shape[0] + 1, w // a.shape[1] + 1))[:h, :w]
def directions(r):
    n = r.count; yy, xx = np.mgrid[0:r.h, 0:r.w]; g = r.region.ravel(); c = np.maximum(np.bincount(g, minlength=n), 1); m = lambda v: np.bincount(g, weights=v.ravel().astype(float), minlength=n) / c
    mx, my = m(xx), m(yy); a, b, k = m(xx * xx) - mx**2, m(yy * yy) - my**2, m(xx * yy) - mx * my; out = np.zeros(n, int)       # 0 horizontal 1 rising 2 vertical 3 falling 4 dabs
    ang = 0.5 * np.degrees(np.arctan2(2 * k, a - b)); out[:] = np.where(np.abs(ang) <= 25, 0, np.where(np.abs(ang) >= 65, 2, np.where(ang > 0, 3, 1)))
    out[np.sqrt((a - b)**2 + 4 * k * k) < 0.12 * (a + b)] = -1; out = np.where(out < 0, 1 - np.arange(n) % 2, out); out[r.labels[r.label_start[:-1], 2] < 9] = 4; return out
def painted(r, regions=None, lines=False):
    """uint8 picture at one pixel per picture pixel, anti-aliased. regions: None = everything."""
    flat = np.asarray(render.painted(r, 1, 3, regions=regions, base=(246, 243, 236)), np.float32); w, h = r.w, r.h; dirs = directions(r)[r.region]; done = np.ones((h, w), bool) if regions is None else np.isin(r.region, list(regions)); out = flat
    def put(shade, light, ks, kl, where): 
        nonlocal out
        a = (shade * ks * where)[..., None]; out = out * (1 - a); a = (light * kl * where)[..., None]; out = out * (1 - a) + 255 * a
    for i, (name, flip, s) in enumerate((("stroke_a", 0, .9), ("stroke_b", 0, .9), ("stroke_c", 0, .9), ("stroke_b", 1, .9), ("stroke_d", 0, .62))): put(tile(name + "_shade", w, h, s, flip), tile(name + "_light", w, h, s, flip), *S["stroke"], (dirs == i) & done)
    if regions is None or len(done): edge = np.zeros((h, w), bool); g = r.region; edge[:, 1:] |= g[:, 1:] != g[:, :-1]; edge[1:] |= g[1:] != g[:-1]; out = out * (1 - (0.10 * (edge & done))[..., None])   # hairline of dried paint
    cs, cl = tile("canvas_shade", w, h), tile("canvas_light", w, h); put(cs, cl, *S["painted"], done); put(cs, cl, *S["raw"], ~done); return Image.fromarray(np.clip(out, 0, 255).astype(np.uint8))
def numbered(r, scale=2):
    """The empty canvas: linen, thin lines, numbers."""
    from PIL import ImageDraw
    k = scale; w, h = r.w * k, r.h * k; im = Image.new("RGB", (w, h), (246, 242, 234)); out = np.asarray(im, np.float32); a = (tile("canvas_shade", w, h, k) * S["raw"][0])[..., None]; out = out * (1 - a); a = (tile("canvas_light", w, h, k) * S["raw"][1])[..., None]; out = out * (1 - a) + 255 * a
    big = Image.fromarray(np.clip(out, 0, 255).astype(np.uint8)).resize((w * 2, h * 2), Image.BILINEAR); dr = ImageDraw.Draw(big); render.draw_lines(r, dr, k * 2, max(1, round(k * 2 * 1.1)), (124, 135, 166)); render.draw_numbers(r, dr, k * 2, color=(58, 67, 100)); return big.resize((w, h), Image.LANCZOS)
