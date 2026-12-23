#!/usr/bin/env python3
"""Builds Daubly/Resources/Assets.xcassets from design/assets and the color tokens below.
usage: python3 tools/import_assets.py [design/assets folder]     (needs Pillow)
Run tools/make_pictures.py afterwards: it adds the built-in pictures to the same catalog."""
import json, os, re, shutil, sys
from PIL import Image
HERE = os.path.dirname(os.path.abspath(__file__)); SRC = sys.argv[1] if len(sys.argv) > 1 else f"{HERE}/../../design/assets"
CAT = f"{HERE}/../Daubly/Resources/Assets.xcassets"; INFO = {"author": "xcode", "version": 1}
# name: (light, dark). Eight digits carry alpha.
COLORS = {
    "Wall": ("E9EEF6", "131726"), "Surface": ("FFFFFF", "1D2236"), "Line": ("D6DDEA", "343C58"), "Ink": ("161A2B", "EEF2FF"), "InkSoft": ("525B78", "A7B0CC"), "DeepInk": ("161A2B", "161A2B"),
    "Cobalt": ("2446D8", "4766F2"), "CobaltDeep": ("14277F", "1C2F9C"), "Link": ("2446D8", "9FB2FF"), "OnCobalt": ("FFFFFF", "FFFFFF"), "Vermilion": ("F0462B", "F0462B"), "Cadmium": ("FFB81C", "FFB81C"), "Viridian": ("0B7359", "4CC7A2"),
    "Linen": ("F6F2EA", "F6F2EA"), "Tray": ("C5A47A", "4D3E37"),
}
# Bitmaps that Core Graphics draws at one pixel per picture pixel, and masks where a compression artefact would show.
SKIP = {"wet_edge"}   # the dabs alone look right in the flow mask
LOSSLESS = re.compile(r"^(canvas_|stroke_|wet_edge|brush_dab_|helper_)")
def write(folder, contents):
    os.makedirs(folder, exist_ok=True)
    with open(f"{folder}/Contents.json", "w") as f: json.dump(contents, f, indent=2, sort_keys=True); f.write("\n")
def color(h): return {"color-space": "srgb", "components": {"red": "0x" + h[0:2], "green": "0x" + h[2:4], "blue": "0x" + h[4:6], "alpha": f"{int(h[6:8], 16) / 255 if len(h) == 8 else 1:.3f}"}}
def imageset(group, name, files, template=False, lossless=False):
    """files: {scale or None: path}. None means one file for every scale."""
    folder = f"{CAT}/{group}/{name}.imageset"; os.makedirs(folder, exist_ok=True); images = []
    if None in files: ext = os.path.splitext(files[None])[1]; shutil.copy(files[None], f"{folder}/{name}{ext}"); images = [{"idiom": "universal", "filename": f"{name}{ext}"}]
    else:
        for scale in ("1x", "2x", "3x"):
            entry = {"idiom": "universal", "scale": scale}
            if scale in files: ext = os.path.splitext(files[scale])[1]; file = f"{name}@{scale}{ext}"; shutil.copy(files[scale], f"{folder}/{file}"); entry["filename"] = file
            images.append(entry)
    props = {**({"template-rendering-intent": "template"} if template else {}), **({"compression-type": "lossless"} if lossless else {})}
    write(folder, {"images": images, "info": INFO, **({"properties": props} if props else {})})
def main():
    for g in ("Colors", "Icons", "Art", "AppIcon.appiconset"): shutil.rmtree(f"{CAT}/{g}", ignore_errors=True)
    write(CAT, {"info": INFO})
    for g in ("Colors", "Icons", "Art", "Pictures"): write(f"{CAT}/{g}", {"info": INFO})
    for name, (light, dark) in COLORS.items():
        write(f"{CAT}/Colors/{name}.colorset", {"info": INFO, "colors": [{"idiom": "universal", "color": color(light)}, {"idiom": "universal", "color": color(dark), "appearances": [{"appearance": "luminosity", "value": "dark"}]}]})
    def collect(folder):
        found = {}
        for file in sorted(os.listdir(folder)):
            m = re.fullmatch(r"([A-Za-z0-9_\-]+?)(?:@([123]x))?\.(png|jpg|jpeg)", file)
            if m and not m[1].startswith("AppIcon"): found.setdefault(m[1], {})[m[2]] = f"{folder}/{file}"
        return found
    for name, files in collect(f"{SRC}/icons").items(): imageset("Icons", name, files, template=True)
    for name, files in collect(SRC).items():
        if name in SKIP: continue
        imageset("Art", name, files, template="mask" in name or name.startswith("helper_"), lossless=bool(LOSSLESS.match(name)))
    icon = f"{CAT}/AppIcon.appiconset"; images = []
    for suffix, look in (("", None), ("-dark", "dark"), ("-tinted", "tinted")):
        path = f"{SRC}/AppIcon-1024{suffix}.png"
        if not os.path.exists(path): print("missing", path); continue
        os.makedirs(icon, exist_ok=True); im = Image.open(path); assert im.size == (1024, 1024), path; im.convert("RGB").save(f"{icon}/AppIcon-1024{suffix}.png")
        entry = {"filename": f"AppIcon-1024{suffix}.png", "idiom": "universal", "platform": "ios", "size": "1024x1024"}
        if look: entry["appearances"] = [{"appearance": "luminosity", "value": look}]
        images.append(entry)
    write(icon, {"images": images, "info": INFO}); print("asset catalog written:", sum(1 for _, d, _ in os.walk(CAT) for x in d if x.endswith("set")), "sets")
if __name__ == "__main__": main()
