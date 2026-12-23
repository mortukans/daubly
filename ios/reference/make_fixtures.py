"""Writes the JSON fixtures of DaublyCoreTests. Every number comes from the Python/C reference, none from Swift."""
import base64, json, os
import numpy as np
from PIL import Image, ImageDraw
import canvas_file, daubly_ref as d, logic_ref as L, verify
HERE = os.path.dirname(os.path.abspath(__file__)); OUT = f"{HERE}/../Core/Tests/DaublyCoreTests/Fixtures"; os.makedirs(OUT, exist_ok=True)
b64 = lambda a: base64.b64encode(np.ascontiguousarray(a).tobytes()).decode()
def save(name, data): json.dump(data, open(f"{OUT}/{name}.json", "w"), separators=(",", ":")); print(name, os.path.getsize(f"{OUT}/{name}.json"))
def scene(w=200, h=150):
    """A small still life with clear shapes, a gradient and a few specks. Drawn here, no photo needed."""
    k = 4; im = Image.new("RGB", (w * k, h * k)); a = np.zeros((h * k, w * k, 3)); y = np.linspace(0, 1, h * k)[:, None, None]; a[:] = np.array([120, 170, 220]) * (1 - y) + np.array([235, 215, 180]) * y; im = Image.fromarray(a.astype(np.uint8)); g = ImageDraw.Draw(im); q = lambda *v: tuple(x * k for x in v)
    g.rectangle(q(0, 108, w, h), fill=(140, 90, 60)); g.ellipse(q(30, 40, 110, 120), fill=(225, 70, 45)); g.ellipse(q(45, 52, 75, 78), fill=(245, 150, 120)); g.polygon(q(120, 112, 150, 30, 182, 112), fill=(40, 110, 80)); g.rectangle(q(66, 24, 71, 46), fill=(70, 50, 30))
    g.ellipse(q(90, 84, 98, 92), fill=(250, 245, 230)); g.ellipse(q(140, 80, 160, 100), fill=(245, 200, 60)); g.ellipse(q(10, 12, 12, 14), fill=(0, 0, 0)); g.line(q(0, 20, 60, 6), fill=(255, 255, 255), width=k)
    a = np.array(im.resize((w, h), Image.LANCZOS)).astype(int); a += np.random.default_rng(3).integers(-4, 5, a.shape); return np.dstack([np.clip(a, 0, 255), np.full((h, w), 255)]).astype(np.uint8)
def pipeline():
    pic = scene(); cases = []
    for colors, detail, edge, masked in ((12, 1.0, 300, False), (16, 0.5, 200, False), (12, 0.8, 260, True)):
        w, h = d.working_size(pic.shape[1], pic.shape[0], edge); mask = None
        if masked: yy, xx = np.mgrid[0:h, 0:w]; mask = np.where((xx - w * .35) ** 2 + (yy - h * .53) ** 2 < (h * .3) ** 2, 255, 40).astype(np.uint8)
        r = d.convert(pic, colors, detail, mask, edge); pick = [[int(x * w), int(y * h)] for x, y in ((.1, .1), (.35, .7), (.75, .4), (.3, .43), (.9, .9))]
        cases.append(dict(colors=colors, detail=detail, longEdge=edge, mask=b64(mask) if masked else None, width=w, height=h, regions=r.count, palette=["%02X%02X%02X" % tuple(c) for c in d.lab_to_rgb8(r.palette)],
                          label=b64(r.label), original=[[*q, *[float(v) for v in r.original[q[1], q[0]]]] for q in pick], smooth=[[*q, *[float(v) for v in r.smooth[q[1], q[0]]]] for q in pick], smallestArea=int(r.area.min()), smallestRadius=float(verify.radii(r).min())))
    save("pipeline", dict(width=pic.shape[1], height=pic.shape[0], rgba=b64(pic), cases=cases))
def geometry():
    """A hand-made region map: islands, a hole, a diagonal contact, regions at every edge."""
    rows = ["aaaaaaaabbbbbbbb", "aaaaaaaabbbbbbbb", "aacccaaabbbbbbbb", "aacdcaaabbbeebbb", "aacccaaabbbeebbb", "aaaaaaaabbbbbbbb", "ffffffffbbbbbbbb", "fffffffgggbbbbbb", "ffffhhhgggiiibbb", "ffffhhhgggiiibbb", "fffffffjjjiiiiii", "fffffffjjjiiiiii"]
    grid = np.array([[ord(c) - 97 for c in row] for row in rows], np.uint8).repeat(6, 0).repeat(6, 1); grid[30:36, 30:36] = 9; h, w = grid.shape
    region = np.zeros((h, w), np.int32); label = np.ascontiguousarray(grid); n = d.lib.d_components(d.p(label), w, h, d.p(region)); edt = np.zeros((h, w), np.float32); d.lib.d_edt(d.p(region), w, h, d.p(edt))
    r = d.Conversion(); r.w, r.h, r.region, r.label, r.count, r.settings = w, h, region, label, n, d.settings(0.5); d.build_outline(r); c = verify.check(r, 4); assert c["gaps"] == 0 and c["overlaps"] == 0 and c["labels_outside"] == 0, c
    save("geometry", dict(width=w, height=h, label=b64(label), region=b64(region), count=n, distance=b64(edt), latticeStart=r.lattice_start.tolist(), lattice=r.lattice.tolist(), closed=[bool(v) for v in r.arc_closed], border=[bool(v) for v in r.arc_border],
         ringRegion=r.ring_region.tolist(), ringStart=r.ring_start.tolist(), ringArcs=r.ring_arcs.tolist(), curveStart=r.curve_start.tolist(), curve=[round(float(v), 4) for v in r.curve], spotStart=r.label_start.tolist(), spots=[[round(float(v), 4) for v in s] for s in r.labels]))
    return r
def files_and_rules():
    r = d.convert(scene(), 12, 1.0, None, 300); r.palette = r.palette; open(f"{OUT}/sample.daubly", "wb").write(canvas_file.encode(r)); rgb = d.lab_to_rgb8(r.palette)
    colors = r.region_color; hits = []; rng = np.random.default_rng(9); painted = sorted(int(v) for v in rng.choice(r.count, r.count // 3, replace=False))
    for _ in range(60):
        x, y = float(np.round(rng.uniform(-4, r.w + 4), 2)), float(np.round(rng.uniform(-4, r.h + 4), 2)); c = int(rng.integers(len(rgb))); tol = float(rng.choice([3, 8, 20])); kind, reg = L.hit(r.region, colors, set(painted), x, y, c, tol); hits.append([x, y, c, tol, kind, reg])
    areas = r.area.tolist(); by = [int(r.area[colors == i].sum()) for i in range(len(rgb))]; pal = ["%02X%02X%02X" % tuple(c) for c in rgb]; plans = []
    for w, h, paper, sheets in ((1000, 750, "a4", 1), (1000, 1000, "a4", 2), (750, 1000, "letter", 3), (1000, 300, "a3", 2), (562, 1000, "a4", 1)): plans.append(dict(width=w, height=h, paper=paper, sheets=sheets, **L.print_plan(w, h, paper, sheets)))
    mixed = []
    for h in pal + ["FFFFFF", "000000", "F2B8C6", "3F7FB0", "7C7A34", "F9C08A"]: m, l = L.mixture(h); mixed.append(dict(hex=h, parts=[[a, b] for a, b in m]))
    plan = L.print_plan(r.w, r.h, "a4", 1)
    save("rules", dict(regions=r.count, areas=areas, colors=colors.tolist(), palette=pal, spots=[[round(float(v), 3) for v in r.labels[r.label_start[i]]] for i in range(r.count)], painted=painted, hits=hits, names=L.names(pal), mixtures=mixed, plans=plans,
         millilitres=L.millilitres(by, plan["scale"]), lapse=[[n, i, L.lapse_start(i, n)] for n, i in ((1, 0), (2, 1), (400, 0), (400, 37), (400, 200), (400, 399))], estimate=L.estimate(areas, len(pal))))
pipeline(); geometry(); files_and_rules()
