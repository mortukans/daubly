"""The .daubly canvas file: written here for the built-in pictures, read by CanvasCoding.swift. Little endian.
'DAUB' | u8 version 1 | u32 length of the payload | payload, raw DEFLATE
payload: u16 width height | u8 colours | u16 regions | u32 arcs | u32 rings
  colours x (u8 r g b) | regions x u8 colour
  arcs x (u8 border | u16 n | (1 + 3n) x (i16 x, i16 y) in 1/32 px)
  rings x (u16 region | u32 n | n x u32 arc * 2 + reversed)
  regions x (u8 n | n x (i16 x, i16 y, i16 radius) in 1/32 px)
  region map as runs, row by row through the whole picture: varint region | varint length"""
import struct, zlib
import numpy as np
import daubly_ref as d
def varint(v):
    out = bytearray()
    while v > 127: out.append(v & 127 | 128); v >>= 7
    out.append(v); return bytes(out)
def q(a): return np.floor(np.asarray(a, float) * 32 + 0.5).astype("<i2").tobytes()
def encode(r):
    rgb = d.lab_to_rgb8(r.palette); arcs = len(r.arc_closed); b = bytearray(struct.pack("<HHBHII", r.w, r.h, len(rgb), r.count, arcs, len(r.ring_region)))
    b += rgb.astype(np.uint8).tobytes() + r.region_color.astype(np.uint8).tobytes()
    for a in range(arcs):
        c = r.curve[r.curve_start[a]:r.curve_start[a + 1]]; b += struct.pack("<BH", int(r.arc_border[a]), (len(c) - 2) // 6) + q(c)
    for i, g in enumerate(r.ring_region):
        v = r.ring_arcs[r.ring_start[i]:r.ring_start[i + 1]]; b += struct.pack("<HI", int(g), len(v)) + v.astype("<u4").tobytes()
    for i in range(r.count):
        l = r.labels[r.label_start[i]:r.label_start[i + 1]]; b += bytes([len(l)]) + q(l)
    flat = r.region.ravel(); cut = np.flatnonzero(np.diff(flat)) + 1; starts = np.concatenate([[0], cut]); lens = np.diff(np.concatenate([starts, [len(flat)]]))
    for s, n in zip(starts, lens): b += varint(int(flat[s])) + varint(int(n))
    z = zlib.compressobj(9, zlib.DEFLATED, -15); return b"DAUB\x01" + struct.pack("<I", len(b)) + z.compress(bytes(b)) + z.flush()
