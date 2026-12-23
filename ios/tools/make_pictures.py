#!/usr/bin/env python3
"""Turns design/assets/pictures into canvases, previews and titles for the built-in shelf.
usage: python3 tools/make_pictures.py [design/assets/pictures folder]
Writes Daubly/Resources/Pictures/<id>.daubly, pictures.json, the preview images in the asset catalog and tools/picture_titles.json."""
import json, os, shutil, sys
import numpy as np
from PIL import Image, ImageFilter
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, f"{HERE}/../reference"); sys.path.insert(0, HERE)
import canvas_file, daubly_ref as d, logic_ref, surface, verify
from import_assets import CAT, INFO, imageset, write
SRC = sys.argv[1] if len(sys.argv) > 1 else f"{HERE}/../../design/assets/pictures"; OUT = f"{HERE}/../Daubly/Resources/Pictures"
# Changes to the designer's wishes after looking at the result: id -> colours, detail.
TUNED = json.load(open(f"{HERE}/picture_tuning.json")) if os.path.exists(f"{HERE}/picture_tuning.json") else {}
def jpg(im, path, side, quality=86): im = im.convert("RGB"); im.thumbnail((side, side), Image.LANCZOS); im.save(path, quality=quality, optimize=True)
def canvas(name, im, colors, detail):
    r = d.convert(np.array(im), colors, detail); check = verify.check(r); assert check["gaps"] < 2e-5 and check["overlaps"] < 2e-5 and check["labels_outside"] == 0, (name, check)
    open(f"{OUT}/{name}.daubly", "wb").write(canvas_file.encode(r)); return r
def source(name):
    """The first picture and the demo pet are the same render."""
    for n in (name, "demo_pet" if name == "corgi" else name):
        if os.path.exists(f"{SRC}/{n}.jpg"): return Image.open(f"{SRC}/{n}.jpg").convert("RGBA")
def main():
    data = json.load(open(f"{SRC}/pictures.json")); shutil.rmtree(OUT, ignore_errors=True); os.makedirs(OUT); shutil.rmtree(f"{CAT}/Pictures", ignore_errors=True); write(f"{CAT}/Pictures", {"info": INFO}); shelf, titles = [], {}; tmp = "/tmp/daubly_pictures"; os.makedirs(tmp, exist_ok=True)
    for p in sorted(data["pictures"], key=lambda p: p["order"]):
        i = p["id"]; im = source(i); t = TUNED.get(i, {})
        if im is None: print(i, "has no picture yet, left out"); continue
        r = canvas(i, im, t.get("colors", p["colours"]), t.get("detail", p["detail"])); jpg(surface.painted(r), f"{tmp}/picture_{i}.jpg", 760); imageset("Pictures", f"picture_{i}", {None: f"{tmp}/picture_{i}.jpg"})
        if not shelf:   # the onboarding shows this one as photo, numbers and painting
            jpg(im, f"{tmp}/photo_{i}.jpg", 1000); imageset("Pictures", f"photo_{i}", {None: f"{tmp}/photo_{i}.jpg"}); jpg(surface.numbered(r), f"{tmp}/numbers_{i}.jpg", 1600, 82); imageset("Pictures", f"numbers_{i}", {None: f"{tmp}/numbers_{i}.jpg"})
        minutes = max(1, int(logic_ref.estimate(r.area, len(r.palette)) / 60 + 0.5)); shelf.append(dict(id=i, width=r.w, height=r.h, colors=len(r.palette), regions=r.count, minutes=minutes)); titles[i] = {**p["title"], "en": p["title"]["en"].replace("Harbour", "Harbor")}
        print(f"{i:18} {r.w:4} x {r.h:4}  {len(r.palette):2} colours  {r.count:4} regions  {minutes:2} min")
    # For debug screens and UI tests only: a photo to convert and a finished portrait.
    if source("demo_pet"): jpg(source("demo_pet"), f"{tmp}/demo_pet.jpg", 1400, 84); imageset("Pictures", "demo_pet", {None: f"{tmp}/demo_pet.jpg"})
    for p in data.get("demo", []):
        if p["id"] == "demo_portrait": canvas(p["id"], source(p["id"]), p["colours"], p["detail"])
    json.dump(shelf, open(f"{OUT}/pictures.json", "w"), indent=1); json.dump(titles, open(f"{HERE}/picture_titles.json", "w", encoding="utf-8"), indent=1, ensure_ascii=False)
if __name__ == "__main__": main()
