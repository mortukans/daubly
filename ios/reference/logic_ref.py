"""Independent Python versions of the small rules: names, mixing, printing, time-lapse, hit test, painting time."""
import math
import numpy as np
from paint_names import NAMES
LIN = [(v / 255 / 12.92) if v / 255 <= 0.04045 else ((v / 255 + 0.055) / 1.055) ** 2.4 for v in range(256)]
def lab_linear(r, g, b):
    l, m, s = (x ** (1 / 3) if x > 0 else 0.0 for x in (0.4122214708*r + 0.5363325363*g + 0.0514459929*b, 0.2119034982*r + 0.6806995451*g + 0.1073969566*b, 0.0883024619*r + 0.2817188376*g + 0.6299787005*b))
    return 0.2104542553*l + 0.7936177850*m - 0.0040720468*s, 1.9779984951*l - 2.4285922050*m + 0.4505937099*s, 0.0259040371*l + 0.7827717662*m - 0.8086757660*s
def rgb(h): h = h.lstrip("#"); return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))
def lab(h): return lab_linear(*(LIN[v] for v in rgb(h)))
def dist2(x, y): return (x[0] - y[0]) ** 2 + 5 * ((x[1] - y[1]) ** 2 + (x[2] - y[2]) ** 2)
def names(palette):
    labs = [lab(n[1]) for n in NAMES]; pairs = sorted((dist2(lab(c), l), i, j) for i, c in enumerate(palette) for j, l in enumerate(labs)); out, used = {}, set()
    for _, i, j in pairs:
        if i not in out and j not in used: out[i] = NAMES[j][0]; used.add(j)
    return [out[i] for i in range(len(palette))]
BASIC = [("white", "F8F7F2", 1), ("black", "1B1B1D", 2.2), ("lemon", "FFDD1F", 1.2), ("ochre", "C98A2B", 1.2), ("vermilion", "E23A22", 1.6), ("crimson", "A8163E", 1.6), ("ultramarine", "23329B", 1.8), ("cyan", "0088C2", 1.8), ("green", "0B7A55", 1.8), ("umber", "5A3A26", 1.6)]
LOGS = [[math.log(max(0.012, LIN[v])) for v in rgb(b[1])] for b in BASIC]
def blend(ch, parts):
    w = [p * BASIC[c][2] for c, p in zip(ch, parts)]; return lab_linear(*(math.exp(sum(a * LOGS[c][k] for a, c in zip(w, ch)) / sum(w)) for k in range(3)))
def candidates():
    n = len(BASIC); out = [((i,), (1,)) for i in range(n)]
    out += [((i, j), (a, b)) for i in range(n) for j in range(i + 1, n) for a in range(1, 9) for b in range(1, 9) if math.gcd(a, b) == 1 and min(a, b) <= 3]
    out += [((i, j, k), (a, b, c)) for i in range(n) for j in range(i + 1, n) for k in range(j + 1, n) for a in range(1, 6) for b in range(1, 4) for c in range(1, 4) if math.gcd(math.gcd(a, b), c) == 1]
    return [(ch, p, blend(ch, p), 0.008 * (len(ch) - 1) + 0.0007 * sum(p)) for ch, p in out]
_C = None
def mixture(h):
    global _C; _C = _C or candidates(); t = lab(h); ch, p, l, _ = min(_C, key=lambda c: math.sqrt(dist2(t, c[2])) + c[3])
    return sorted(((BASIC[i][0], q) for i, q in zip(ch, p)), key=lambda x: (-x[1], [b[0] for b in BASIC].index(x[0]))), l
PAPER = {"a4": (595.28, 841.89), "a3": (841.89, 1190.55), "letter": (612, 792)}; MARGIN, OVERLAP = 28.0, 28.35
def print_plan(w, h, paper, sheets):
    room = lambda page, n: (page - 2 * MARGIN) + (n - 1) * (page - 2 * MARGIN - OVERLAP)
    def fit(pw, ph):
        wide = w >= h; along, size, page = (room(pw, sheets) / w, h, ph) if wide else (room(ph, sheets) / h, w, pw); n = 1
        while n < sheets and room(page, n) < size * along - 0.01: n += 1
        return min(along, room(page, n) / size), (sheets if wide else n), (n if wide else sheets)
    pw, ph = PAPER[paper]; p, l = fit(pw, ph), fit(ph, pw); land = l[1] * l[2] < p[1] * p[2] if abs(l[0] - p[0]) < 1e-6 else l[0] > p[0]; s, c, r = l if land else p
    if land: pw, ph = ph, pw
    tiles = [(i, j, i * (pw - 2 * MARGIN - OVERLAP) / s, j * (ph - 2 * MARGIN - OVERLAP) / s, min(w, i * (pw - 2 * MARGIN - OVERLAP) / s + (pw - 2 * MARGIN) / s), min(h, j * (ph - 2 * MARGIN - OVERLAP) / s + (ph - 2 * MARGIN) / s),
              (pw - w * s) / 2 if c == 1 else MARGIN, (ph - h * s) / 2 if r == 1 else MARGIN) for j in range(r) for i in range(c)]
    return dict(landscape=land, scale=s, columns=c, rows=r, tiles=tiles, cm=[w * s / 72 * 2.54, h * s / 72 * 2.54])
def millilitres(areas_by_color, scale): return [max(1, math.ceil(a * (scale / 72 * 2.54) ** 2 / 35 * 1.2 * 2) / 2) for a in areas_by_color]
def lapse_start(i, n, intro=0.7, painting=7.3, flow=0.45):
    if n < 2: return intro
    p = i / (n - 1); return intro + (p + 0.55 * math.sin(2 * math.pi * p) / (2 * math.pi)) * (painting - flow)
def estimate(areas, colors): return colors * 4 + sum(1.9 if a < 200 else 1.4 for a in areas)
def hit(region_map, colors, painted, x, y, color, tol):
    h, w = region_map.shape; under = int(region_map[int(y), int(x)]) if 0 <= x < w and 0 <= y < h else None
    if under is not None and colors[under] == color and under not in painted: return ["hit", under]
    yy, xx = np.mgrid[0:h, 0:w]; d = (xx + 0.5 - x) ** 2 + (yy + 0.5 - y) ** 2; best = None
    for j, i in zip(*np.nonzero(d <= tol * tol)):
        r = int(region_map[j, i])
        if colors[r] == color and r not in painted and (best is None or d[j, i] < best[0]): best = (d[j, i], r)
    if best: return ["hit", best[1]]
    return ["outside", -1] if under is None else ["painted" if under in painted else "other", under]
