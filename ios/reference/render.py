"""Draws a conversion with cairo-free tools: Pillow with supersampling. Line art, painted picture, contact sheets."""
import numpy as np
from PIL import Image, ImageDraw, ImageFont
import daubly_ref as d
def flat(segs_ring, k, steps=6):
    pts = []
    for start, segs in segs_ring:
        x0, y0 = start; pts.append((x0 * k, y0 * k))
        for a, b, c, e, x, y in segs:
            n = max(2, min(24, int(steps * (abs(x - x0) + abs(y - y0)) ** 0.5 / 1.5) + 1))
            for i in range(1, n + 1):
                t = i / n; s = 1 - t; pts.append(((s*s*s*x0 + 3*s*s*t*a + 3*s*t*t*c + t*t*t*x) * k, (s*s*s*y0 + 3*s*s*t*b + 3*s*t*t*e + t*t*t*y) * k))
            x0, y0 = x, y
    return pts
def font(size):
    for f in ("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf", "/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf"):
        try: return ImageFont.truetype(f, size)
        except OSError: pass
    return ImageFont.load_default()
def painted(r, scale=2, ss=2, regions=None, lines=False, numbers=False, base=(255, 255, 255)):
    k = scale * ss; W, H = r.w * k, r.h * k; im = Image.new("RGB", (W, H), base); dr = ImageDraw.Draw(im); rg = d.rings(r); rgb = d.lab_to_rgb8(r.palette)
    outer = [max(abs(ring_area(flat(g, 1, 2))) for g in q) for q in rg]
    for i in sorted(range(r.count), key=lambda i: -outer[i]):     # holes are painted over by their islands
        if regions is not None and i not in regions: continue
        for j, ring in enumerate(rg[i]):
            pts = flat(ring, k)
            if ring_area(pts) > 0: dr.polygon(pts, fill=tuple(int(v) for v in rgb[r.region_color[i]]))
    if lines: draw_lines(r, dr, k, max(1, int(ss * scale * 0.55)))
    if numbers: draw_numbers(r, dr, k, skip=regions)
    return im.resize((r.w * scale, r.h * scale), Image.LANCZOS)
def ring_area(p): return 0.5 * sum(p[i-1][0] * p[i][1] - p[i][0] * p[i-1][1] for i in range(len(p)))
def draw_lines(r, dr, k, width, color=(120, 128, 150)):
    for a in range(len(r.arc_closed)): dr.line(flat([d.arc_segments(r, a)], k), fill=color, width=width, joint="curve")
def draw_numbers(r, dr, k, skip=None, color=(70, 78, 105)):
    cache = {}
    for i in range(r.count):
        if skip is not None and i in skip: continue
        for x, y, rad in r.labels[r.label_start[i]:r.label_start[i + 1]]:
            t = str(r.region_color[i] + 1); size = max(5, int(min(rad * (1.25 if len(t) == 1 else 1.02), 15) * k)); f = cache.setdefault(size, font(size)); dr.text((x * k, y * k), t, font=f, fill=color, anchor="mm")
def lineart(r, scale=2, ss=2):
    k = scale * ss; im = Image.new("RGB", (r.w * k, r.h * k), (255, 255, 255)); dr = ImageDraw.Draw(im); draw_lines(r, dr, k, max(1, int(k * 0.5))); draw_numbers(r, dr, k); return im.resize((r.w * scale, r.h * scale), Image.LANCZOS)
