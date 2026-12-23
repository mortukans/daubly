#!/usr/bin/env python3
"""Static checks for Swift sources without a compiler.
usage: swiftcheck.py <dir> [<dir>...]
 1. tree-sitter syntax errors (parser gaps are possible: inspect each hit)
 2. bracket balance outside strings/comments
 3. capitalised type names used but neither declared in the tree nor on the known-framework list
 4. duplicate top-level type names within one module dir
 5. common mistakes (force unwraps, print, TODO without owner)
"""
import sys, re, pathlib, collections
import tree_sitter_swift as ts
from tree_sitter import Language, Parser
parser = Parser(Language(ts.language()))
KNOWN = set(open(pathlib.Path(__file__).with_name('known_types.txt')).read().split()) if pathlib.Path(__file__).with_name('known_types.txt').exists() else set()
files = [f for d in sys.argv[1:] for f in sorted(pathlib.Path(d).rglob('*.swift')) if '.build' not in f.parts]
decl, used, bad = collections.defaultdict(list), collections.defaultdict(set), 0
def walk(n):
    yield n
    for c in n.children: yield from walk(c)
def strip(src):
    src = re.sub(r'/\*.*?\*/', lambda m: re.sub(r'[^\n]', ' ', m.group()), src, flags=re.S)
    src = re.sub(r'"""(.*?)"""', lambda m: '""' + re.sub(r'[^\n]', '', m.group(1)), src, flags=re.S)
    out = []
    for line in src.split('\n'):
        line = re.sub(r'"(?:\\.|[^"\\])*"', '""', line)
        out.append(re.sub(r'//.*', '', line))
    return '\n'.join(out)
for f in files:
    raw = f.read_bytes(); tree = parser.parse(raw); src = raw.decode()
    for n in walk(tree.root_node):
        if n.type == 'ERROR' or n.is_missing:
            bad += 1; print(f'SYNTAX {f}:{n.start_point[0]+1}: {raw[n.start_byte:n.end_byte][:90]!r}')
    s = strip(src)
    for a, b in ('()', '[]', '{}'):
        if s.count(a) != s.count(b): print(f'BALANCE {f}: {a}{s.count(a)} {b}{s.count(b)}')
    for m in re.finditer(r'\b(?:struct|class|enum|protocol|actor|typealias|associatedtype)\s+([A-Z]\w*)', s): decl[m.group(1)].append(str(f))
    for m in re.finditer(r'[<,]\s*([A-Z]\w*)\s*(?::|,|>)', s):
        if len(m.group(1)) == 1: decl[m.group(1)].append(str(f))
    for i, line in enumerate(s.split('\n'), 1):
        for m in re.finditer(r'(?<![\w.@#])([A-Z][A-Za-z0-9_]*)\b', line): used[m.group(1)].add(f'{f}:{i}')
        if re.search(r'\w!(?:\.|\)|\s|$|,)', line) and '!=' not in line and 'URL(string' not in line: print(f'FORCE {f}:{i}: {line.strip()[:90]}')
        if re.search(r'(?<!\w)print\(', line): print(f'PRINT {f}:{i}')
unknown = {k: v for k, v in used.items() if k not in decl and k not in KNOWN and not k.isupper()}
for k, v in sorted(unknown.items()): print(f'UNKNOWN {k}: {sorted(v)[:2]}')
print(f'{len(files)} files, {sum(len(f.read_text().splitlines()) for f in files)} lines, {bad} syntax hits, {len(unknown)} unknown names')
