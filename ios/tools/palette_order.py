"""Is the palette of the reference engine light to dark once its colours are fitted into sRGB? Same picture and settings as
testLightToDarkAndNoTwoAlike. Needs numpy and a C compiler. Run from ios/: python3 tools/palette_order.py"""
import base64, json, sys
import numpy as np
sys.path.insert(0, "reference")
import daubly_ref as d

f = json.load(open("Core/Tests/DaublyCoreTests/Fixtures/pipeline.json"))
rgba = np.frombuffer(base64.b64decode(f["rgba"]), np.uint8).reshape(f["height"], f["width"], 4)
r = d.convert(rgba, colors=20, detail=0.7, long_edge=240)


def lightness(rgb):
    v = np.asarray(rgb, float) / 255
    v = np.where(v <= 0.04045, v / 12.92, ((v + 0.055) / 1.055) ** 2.4)
    lms = np.cbrt(v @ np.array([[0.4122214708, 0.2119034982, 0.0883024619], [0.5363325363, 0.6806995451, 0.2817188376], [0.0514459929, 0.1073969566, 0.6299787005]]))
    return float(lms @ np.array([0.2104542553, 0.7936177850, -0.0040720468]))


before = [float(c[0]) for c in r.palette]
after = [lightness(c) for c in d.lab_to_rgb8(r.palette)]
for i, (x, y) in enumerate(zip(before, after)):
    print("%2d  computed %.4f  shown %.4f%s" % (i + 1, x, y, "   <- lighter than the number before" if i and y > after[i - 1] + 0.004 else ""))
