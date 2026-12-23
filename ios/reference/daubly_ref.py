"""Python face of the reference engine (daubly_core.c). Same stages, same constants as the Swift package DaublyCore."""
import ctypes as C, math, os, subprocess, time
import numpy as np
HERE = os.path.dirname(os.path.abspath(__file__)); SO = f"{HERE}/build/libdaubly.so"
if not os.path.exists(SO) or os.path.getmtime(SO) < os.path.getmtime(f"{HERE}/daubly_core.c"):
    os.makedirs(f"{HERE}/build", exist_ok=True)
    subprocess.run(["cc", "-O2", "-shared", "-fPIC", "-o", SO, f"{HERE}/daubly_core.c", "-lm"], check=True)
lib = C.CDLL(SO)
F, I, U8, D, V = C.c_float, C.c_int, C.c_uint8, C.c_double, C.c_void_p
class IBuf(C.Structure): _fields_ = [("data", C.POINTER(C.c_int32)), ("count", I), ("cap", I)]
class FBuf(C.Structure): _fields_ = [("data", C.POINTER(F)), ("count", I), ("cap", I)]
class Contours(C.Structure):
    _fields_ = [(n, IBuf) for n in ("latticeStart", "lattice", "arcLeft", "arcClosed", "arcBorder", "ringRegion", "ringStart", "ringArcs", "curveStart")] + [("curve", FBuf), ("labels", FBuf), ("labelStart", IBuf)]
class RegionParams(C.Structure): _fields_ = [(n, F) for n in ("minArea", "minRadius", "background", "face", "rescue", "corner")]
lib.d_trace.restype = C.POINTER(Contours)
def p(a): return None if a is None else a.ctypes.data_as(V)
def arr(b, t): return np.ctypeslib.as_array(b.data, (b.count,)).astype(t).copy() if b.count else np.zeros(0, t)

def lerp(a, b, t): return a + (b - a) * t
def settings(detail):
    """Everything the Detail slider (0 calm ... 1 fine) controls."""
    return dict(sigmaS=lerp(16, 5, detail), sigmaR=lerp(0.45, 0.20, detail), rounds=3, blur=2, crisp=(2, 2), calm=0.45, vivid=1.18, levels=0.5, local=0.5, localLimit=0.08, localRadius=16,
                beta=lerp(0.0012, 0.0004, detail), icm=6,
                minArea=lerp(300, 44, detail ** 0.6), minRadius=lerp(6.0, 2.6, detail ** 0.6), background=1.45, face=0.62, rescue=0.10, corner=1.2,
                sigma=3.0, tol=0.5, limit=2.0)
MIN_DISTANCE = 0.035

def lab_to_rgb8(lab):
    lab = np.asarray(lab, float); l, a, b = lab[..., 0], lab[..., 1], lab[..., 2]
    L, M, S = (l + 0.3963377774 * a + 0.2158037573 * b) ** 3, (l - 0.1055613458 * a - 0.0638541728 * b) ** 3, (l - 0.0894841775 * a - 1.2914855480 * b) ** 3
    rgb = np.stack([4.0767416621 * L - 3.3077115913 * M + 0.2309699292 * S, -1.2684380046 * L + 2.6097574011 * M - 0.3413193965 * S, -0.0041960863 * L - 0.7034186147 * M + 1.7076147010 * S], -1)
    rgb = np.clip(rgb, 0, 1); s = np.where(rgb <= 0.0031308, 12.92 * rgb, 1.055 * rgb ** (1 / 2.4) - 0.055); return np.floor(s * 255 + 0.5).astype(np.uint8)

class Conversion: pass
def working_size(w, h, long_edge=1000):
    k = long_edge / max(w, h); return max(8, int(math.floor(w * k + 0.5))), max(8, int(math.floor(h * k + 0.5)))

def convert(rgba, colors=24, detail=0.5, mask=None, long_edge=1000, seed=2026, **override):
    """rgba: uint8 H x W x 4. mask: uint8 of the working size, 0 background, 128 ordinary, 255 face."""
    s = settings(detail); s.update(override); t0 = time.time(); r = Conversion(); r.settings = s; r.time = {}
    def lap(name):
        nonlocal t0; r.time[name] = round(time.time() - t0, 3); t0 = time.time()
    rgba = np.ascontiguousarray(rgba); sh, sw = rgba.shape[:2]; w, h = working_size(sw, sh, long_edge); r.w, r.h = w, h
    lab = np.zeros((h, w, 3), np.float32); lib.d_resample(p(rgba), sw, sh, w, h, p(lab)); r.original = lab.copy(); lap("resample")
    lib.d_tone(p(lab), w, h, F(s["vivid"]), F(s["levels"]), F(s["local"]), F(s["localLimit"]), s["localRadius"]); lib.d_blur(p(lab), w, h, s["blur"]); lib.d_smooth(p(lab), w, h, F(s["sigmaS"]), F(s["sigmaR"]), s["rounds"], p(mask), F(s["calm"]));
    for q in s["crisp"]: lib.d_crisp(p(lab), w, h, q)
    r.smooth = lab; lap("smooth")
    pal = np.zeros((colors * 2 + 4, 3), np.float32)
    k = lib.d_palette(p(lab), w * h, p(mask), colors, F(s.get("minDist", MIN_DISTANCE)), C.c_uint64(seed), 6, p(pal)); pal = pal[:k].copy(); lap("palette")
    label = np.zeros((h, w), np.uint8); lib.d_assign(p(lab), w, h, p(pal), k, F(s["beta"]), s["icm"], p(label)); r.first_label = label.copy(); lap("assign")
    region = np.zeros((h, w), np.int32); rp = RegionParams(s["minArea"], s["minRadius"], s["background"], s["face"], s["rescue"], s["corner"])
    n = lib.d_regions(p(lab), w, h, p(pal), k, p(mask), C.byref(rp), p(label), p(region)); lap("regions")
    r.palette_raw = pal.copy()
    label, pal = finish_palette(lab, label, pal)
    r.label, r.region, r.count, r.palette = label, region, n, pal
    build_outline(r); lap("contours"); return r

VIVID = 1.0
def finish_palette(lab, label, pal):
    """Drops unused colours, moves each colour to the mean of what it really covers, a little more vivid, light to dark."""
    k = len(pal); flat = label.ravel(); n = np.bincount(flat, minlength=k)
    mean = np.stack([np.bincount(flat, weights=lab[..., c].ravel().astype(float), minlength=k) for c in range(3)], 1) / np.maximum(n, 1)[:, None]
    used = [i for i in range(k) if n[i] > 0]; new = {i: 0.35 * pal[i] + 0.65 * mean[i] for i in used}
    used.sort(key=lambda i: (-new[i][0], i)); lut = np.zeros(k, np.uint8)
    for j, i in enumerate(used): lut[i] = j
    out = np.array([new[i] for i in used], float); out[:, 1:] *= VIVID; return lut[label], out.astype(np.float32)

def build_outline(r):
    s = r.settings; c = lib.d_trace(p(r.region), r.w, r.h, r.count)
    lib.d_curves(c, r.w, r.h, D(s["sigma"]), D(s["tol"]), D(s["limit"])); lib.d_labels(c, p(r.region), r.w, r.h, r.count, F(150))
    k = c.contents
    r.lattice_start, r.lattice = arr(k.latticeStart, int), arr(k.lattice, int); r.arc_closed, r.arc_border = arr(k.arcClosed, int), arr(k.arcBorder, int)
    r.ring_region, r.ring_start, r.ring_arcs = arr(k.ringRegion, int), arr(k.ringStart, int), arr(k.ringArcs, int)
    r.curve_start, r.curve = arr(k.curveStart, int), arr(k.curve, np.float32); r.label_start, r.labels = arr(k.labelStart, int), arr(k.labels, np.float32).reshape(-1, 3)
    lib.d_free(c); r.region_color = np.zeros(r.count, int); r.region_color[r.region.ravel()] = r.label.ravel(); r.area = np.bincount(r.region.ravel(), minlength=r.count)

def arc_segments(r, a, rev=False):
    d = r.curve[r.curve_start[a]:r.curve_start[a + 1]].astype(float); start = (d[0], d[1]); seg = d[2:].reshape(-1, 6)
    if not rev: return start, [tuple(x) for x in seg]
    pts = [start] + [(q[4], q[5]) for q in seg]; return pts[-1], [(seg[i][2], seg[i][3], seg[i][0], seg[i][1], *pts[i]) for i in range(len(seg) - 1, -1, -1)]
def rings(r):
    """region -> list of rings, each a list of (start, cubics)."""
    out = [[] for _ in range(r.count)]
    for i, g in enumerate(r.ring_region): out[g].append([arc_segments(r, v >> 1, bool(v & 1)) for v in r.ring_arcs[r.ring_start[i]:r.ring_start[i + 1]]])
    return out
def svg_path(region_rings, digits=1):
    f = lambda v: f"{v:.{digits}f}".rstrip("0").rstrip("."); parts = []
    for ring in region_rings:
        parts.append(f"M{f(ring[0][0][0])} {f(ring[0][0][1])}")
        for _, segs in ring: parts += ["C" + " ".join(f(v) for v in s) for s in segs]
        parts.append("Z")
    return "".join(parts)
