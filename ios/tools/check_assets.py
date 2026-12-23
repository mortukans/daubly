#!/usr/bin/env python3
"""Every image and colour name in the Swift sources must exist in the asset catalog, every file in a set must exist,
and every bundled font must be listed in project.yml.   usage: python3 tools/check_assets.py"""
import json, os, re, sys
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."); APP = f"{ROOT}/Daubly"; CAT = f"{APP}/Resources/Assets.xcassets"
images, colors, problems, used = set(), set(), [], set()
for d, dirs, files in os.walk(CAT):
    base, ext = os.path.splitext(os.path.basename(d))
    if ext == ".imageset": images.add(base)
    if ext == ".colorset": colors.add(base)
    if ext in (".imageset", ".appiconset"):
        data = json.load(open(f"{d}/Contents.json"))
        for i in data["images"]:
            if "filename" in i and not os.path.exists(f"{d}/{i['filename']}"): problems.append(f"file missing: {d}/{i['filename']}")
        listed = {i.get("filename") for i in data["images"]}
        problems += [f"file not listed: {d}/{f}" for f in files if f != "Contents.json" and f not in listed]
src = {os.path.join(d, f): open(os.path.join(d, f), encoding="utf-8").read() for d, _, fs in os.walk(APP) for f in fs if f.endswith(".swift")}
text = "\n".join(src.values())
shelf = json.load(open(f"{APP}/Resources/Pictures/pictures.json"))
for p in shelf:
    for need in (f"picture_{p['id']}",):
        if need not in images: problems.append(f"picture {need} is not in the catalog")
    if not os.path.exists(f"{APP}/Resources/Pictures/{p['id']}.daubly"): problems.append(f"canvas {p['id']}.daubly is missing")
for kind in ("photo", "numbers"):
    if shelf and f"{kind}_{shelf[0]['id']}" not in images: problems.append(f"the onboarding needs {kind}_{shelf[0]['id']}")
literals = set(re.findall(r'"([A-Za-z][A-Za-z0-9_]*)"', text))
# Icons are named without their prefix, in Icon("x"), icon: "x", the easel tips and the ternaries around them.
ICON = re.compile(r'(?:\bIcon\(|icon: |backIcon: |row\()(?:[^,()"]*\?\s*)?"([a-z0-9_]+)"(?:\s*:\s*"([a-z0-9_]+)")?')
for path, code in src.items():
    rel = os.path.relpath(path, ROOT)
    for a, b in ICON.findall(code):
        for name in (a, b):
            if name: used.add("icon_" + name)
            if name and "icon_" + name not in images: problems.append(f"{rel}: icon {name!r} is not in the catalog")
    for a, b in re.findall(r'(?:Image|UIImage)\((?:decorative: |named: )?(?:[^,()"]*\?\s*)?"([a-z0-9_]+)"(?:\s*:\s*"([a-z0-9_]+)")?', code) + [(x, "") for x in re.findall(r'image: "([a-z0-9_]+)"', code)]:
        for name in (a, b):
            if not name: continue
            used.add(name)
            if name not in images and not any(i.startswith(name) for i in images): problems.append(f"{rel}: image {name!r} is not in the catalog")
    for name in re.findall(r'(?<!UI)Color\("([^"\\]+)"', code) + re.findall(r'UIColor\(named: "([^"\\]+)"', code):
        if name not in colors: problems.append(f"{rel}: colour {name!r} is not in the catalog")
prefixes = [p for p in literals if p.endswith("_")] + ["pot_", "frame_", "paintbox_", "stroke_", "canvas_", "picture_", "photo_", "numbers_", "brush_dab_", "helper_"]
unused = [i for i in sorted(images) if i not in used and i not in literals and not any(i.startswith(p) for p in prefixes)]
project = open(f"{ROOT}/project.yml").read()
for f in sorted(os.listdir(f"{APP}/Resources/Fonts")):
    if f not in project: problems.append(f"font {f} is not in UIAppFonts")
print(f"{len(images)} images, {len(colors)} colours"); 
if unused: print("not used by code:", ", ".join(unused))
for c in sorted(colors - literals): print("colour not used by code:", c)
for p in problems: print("PROBLEM", p)
print("OK" if not problems else f"{len(problems)} problems"); sys.exit(1 if problems else 0)
