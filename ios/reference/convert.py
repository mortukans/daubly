#!/usr/bin/env python3
"""Turns a picture into a paint-by-numbers canvas.
usage: convert.py in.jpg out_prefix [--colors 24] [--detail 0.5] [--size 1000] [--scale 2] [--mask mask.png] [--face x,y,w,h]
                  [--progress 0.4] [--colors-done 1,5,7] [--canvas]
Writes  out_prefix_lines.png     thin grey contours and numbers on white
        out_prefix_painted.png   every region painted
        out_prefix_progress.png  only with --progress or --colors-done: part painted, the rest still numbered
        out_prefix_lines.svg     the same line art as vectors
        out_prefix.json          size, palette, regions (colour number, area, SVG path, number positions)
        out_prefix.daubly        only with --canvas: the file the app loads
--detail 0 (few large areas) ... 1 (fine). --mask: same proportions as the picture, 0 background, 128 ordinary, 255 face.
--face: face rectangles in pixels of the input picture, may be repeated. The app finds faces and subject by itself.
--progress paints whole colours, light ones first, until that share of the regions is done."""
import argparse, json, os, sys
import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageOps
import daubly_ref as d, render, canvas_file
def main():
    a = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter); a.add_argument("input"); a.add_argument("prefix")
    a.add_argument("--colors", type=int, default=24); a.add_argument("--detail", type=float, default=0.5); a.add_argument("--size", type=int, default=1000); a.add_argument("--scale", type=int, default=2)
    a.add_argument("--mask"); a.add_argument("--face", action="append", default=[]); a.add_argument("--progress", type=float); a.add_argument("--colors-done"); a.add_argument("--canvas", action="store_true"); o = a.parse_args()
    if not 2 <= o.colors <= 40: sys.exit("--colors must be between 2 and 40")
    im = ImageOps.exif_transpose(Image.open(o.input)).convert("RGBA"); w, h = d.working_size(*im.size, o.size); mask = None
    if o.mask: mask = Image.open(o.mask).convert("L").resize((w, h), Image.BILINEAR)
    if o.face:
        mask = mask or Image.new("L", (w, h), 128); k = w / im.width; dr = ImageDraw.Draw(mask)
        for f in o.face: x, y, fw, fh = (float(v) * k for v in f.split(",")); dr.ellipse((x, y, x + fw, y + fh), fill=255)
        mask = mask.filter(ImageFilter.GaussianBlur(10))
    r = d.convert(np.array(im), o.colors, min(1, max(0, o.detail)), None if mask is None else np.ascontiguousarray(np.array(mask)), o.size)
    os.makedirs(os.path.dirname(os.path.abspath(o.prefix)), exist_ok=True); rgb = d.lab_to_rgb8(r.palette); rg = d.rings(r)
    render.lineart(r, o.scale).save(o.prefix + "_lines.png"); render.painted(r, o.scale).save(o.prefix + "_painted.png")
    if o.progress is not None or o.colors_done:
        if o.colors_done: done = {i for i in range(r.count) if r.region_color[i] + 1 in {int(v) for v in o.colors_done.split(",")}}
        else:
            order = sorted(range(r.count), key=lambda i: (r.region_color[i], -r.area[i])); done = set(order[:round(o.progress * r.count)])
        render.painted(r, o.scale, regions=done, lines=True, numbers=True).save(o.prefix + "_progress.png")
    paths = [d.svg_path(x) for x in rg]
    data = dict(width=r.w, height=r.h, palette=[dict(number=i + 1, hex="#%02X%02X%02X" % tuple(c), regions=int((r.region_color == i).sum())) for i, c in enumerate(rgb)],
                regions=[dict(id=i, number=int(r.region_color[i]) + 1, area=int(r.area[i]), path=paths[i], labels=[[round(float(v), 1) for v in l] for l in r.labels[r.label_start[i]:r.label_start[i + 1]]]) for i in range(r.count)])
    json.dump(data, open(o.prefix + ".json", "w"), separators=(",", ":"))
    with open(o.prefix + "_lines.svg", "w") as f:
        f.write(f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {r.w} {r.h}"><g fill="none" stroke="#8A93AB" stroke-width="0.9">' + "".join(f'<path d="{d.svg_path([[d.arc_segments(r, i)]]).rstrip("Z")}"/>' for i in range(len(r.arc_closed))) + '</g><g fill="#5A6382" text-anchor="middle" font-family="-apple-system,Helvetica,Arial,sans-serif">')
        for x in data["regions"]:
            for lx, ly, rad in x["labels"]: s = min(rad * (1.25 if x["number"] < 10 else 1.02), 15); f.write(f'<text x="{lx}" y="{ly + s * 0.36:.1f}" font-size="{s:.1f}">{x["number"]}</text>')
        f.write("</g></svg>")
    if o.canvas: open(o.prefix + ".daubly", "wb").write(canvas_file.encode(r))
    print(f"{r.w} x {r.h}, {len(rgb)} colours, {r.count} regions, smallest {r.area.min()} px")
if __name__ == "__main__": main()
