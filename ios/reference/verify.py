"""Proof that a conversion is paintable. Rasterises every region's own path and compares with the label map.
usage: python3 verify.py picture [colours detail]"""
import sys
import numpy as np
from PIL import Image
import daubly_ref as d

def flatten(ring, steps=10):
    pts = []
    for start, segs in ring:
        x0, y0 = start
        for a, b, c, e, x, y in segs:
            n = steps if abs(x - x0) + abs(y - y0) > 1 else 3; t = np.arange(n) / n; s = 1 - t
            pts.append(np.stack([s**3*x0 + 3*s*s*t*a + 3*s*t*t*c + t**3*x, s**3*y0 + 3*s*s*t*b + 3*s*t*t*e + t**3*y], 1)); x0, y0 = x, y
    return np.concatenate(pts)

def check(r, k=2):
    """k samples per pixel edge. Returns a dict of findings, all shares of the picture."""
    W, H = r.w * k, r.h * k; cover = np.zeros((H, W), np.uint8); paint = np.full((H, W), -1, np.int32); rg = d.rings(r); area = 0.0; low = 1e9; escaped = 0
    for i, region in enumerate(rg):
        polys = [flatten(ring) for ring in region]; allp = np.concatenate(polys); y0, y1 = max(0, int(allp[:, 1].min() * k) - 1), min(H, int(allp[:, 1].max() * k) + 2); x0, x1 = max(0, int(allp[:, 0].min() * k) - 1), min(W, int(allp[:, 0].max() * k) + 2)
        acc = np.zeros((y1 - y0, x1 - x0 + 1), np.int32); segs = []
        for poly in polys:
            q = np.roll(poly, -1, 0); area += 0.5 * float((poly[:, 0] * q[:, 1] - q[:, 0] * poly[:, 1]).sum()); segs.append(np.concatenate([poly, q], 1))
        s = np.concatenate(segs)
        for ax, ay, bx, by in s:
            if ay == by: continue
            sign, tx, ty, ux, uy = (1, ax, ay, bx, by) if ay < by else (-1, bx, by, ax, ay)
            a, b = int(np.ceil(ty * k - 0.5)), int(np.ceil(uy * k - 0.5)); rows = np.arange(max(a, y0), min(b, y1))
            if len(rows) == 0: continue
            x = tx + ((rows + 0.5) / k - ty) * (ux - tx) / (uy - ty); col = np.clip(np.ceil(x * k - 0.5).astype(int) - x0, 0, x1 - x0); np.add.at(acc, (rows - y0, col), -sign)
        wind = np.cumsum(acc, 1)[:, :-1]; inside = wind != 0; cover[y0:y1, x0:x1] += inside.astype(np.uint8); paint[y0:y1, x0:x1][inside] = i
        for x, y, rad in r.labels[r.label_start[i]:r.label_start[i + 1]]:
            a, b = s[:, :2], s[:, 2:]; e = b - a; t = np.clip(((np.array([x, y]) - a) * e).sum(1) / np.maximum((e * e).sum(1), 1e-12), 0, 1); dist = float(np.sqrt(((a + e * t[:, None] - [x, y]) ** 2).sum(1).min())); low = min(low, dist)
            hit = wind[min(int(y * k), H - 1) - y0, min(int(x * k), W - 1) - x0]; escaped += hit == 0
    centre = paint[k // 2::k, k // 2::k]
    return dict(gaps=float((cover == 0).mean()), overlaps=float((cover > 1).mean()), area_error=abs(area / (r.w * r.h) - 1), pixels_moved=float((centre != r.region).mean()), label_clearance=low, labels_outside=int(escaped))

def radii(r):
    e = np.zeros((r.h, r.w), np.float32); d.lib.d_edt(d.p(r.region), r.w, r.h, d.p(e)); m = np.zeros(r.count); np.maximum.at(m, r.region.ravel(), e.ravel()); return np.sqrt(m) - 0.5
if __name__ == "__main__":
    a = np.array(Image.open(sys.argv[1]).convert("RGBA")); r = d.convert(a, int(sys.argv[2]) if len(sys.argv) > 2 else 24, float(sys.argv[3]) if len(sys.argv) > 3 else 0.5)
    print(r.count, "regions, smallest area", r.area.min(), "smallest radius", radii(r).min().round(2)); print(check(r))
