#!/usr/bin/env python3
"""Finds `let x = ...` followed by `guard let x` in the same scope, which Swift rejects, and duplicate locals.
usage: python3 tools/check_shadow.py <dir>..."""
import pathlib, sys
import tree_sitter_swift as ts
from tree_sitter import Language, Parser
parser = Parser(Language(ts.language())); hits = 0
def names(node, src):
    out = []
    for c in node.children:
        if c.type in ("pattern",):
            stack = [c]
            while stack:
                n = stack.pop()
                if n.type == "simple_identifier": out.append(src[n.start_byte:n.end_byte].decode())
                stack += n.children
    return out
def visit(node, src, path):
    global hits
    if node.type in ("statements", "source_file"):
        seen = {}
        for c in node.children:
            found = []
            if c.type == "property_declaration": found = names(c, src)
            elif c.type == "guard_statement":
                text = src[c.start_byte:c.end_byte].decode().split(" else")[0]
                import re; found = re.findall(r"(?:guard|,)\s*(?:let|var)\s+(\w+)", text)
            for n in found:
                if n in seen and n != "_": hits += 1; print(f"REDECLARED {path}:{c.start_point[0] + 1}: {n} (first line {seen[n]})")
                seen.setdefault(n, c.start_point[0] + 1)
    for c in node.children: visit(c, src, path)
for d in sys.argv[1:]:
    for f in sorted(pathlib.Path(d).rglob("*.swift")):
        b = f.read_bytes(); visit(parser.parse(b).root_node, b, f)
print(f"{hits} redeclarations"); sys.exit(1 if hits else 0)
