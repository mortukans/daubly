#!/usr/bin/env python3
"""Compares every call of the project's own initialisers and functions with their declarations.
usage: python3 tools/check_calls.py
A help for machines without a Swift compiler: argument labels, order, missing arguments, members that do not exist
on our enums used as namespaces, bodies longer than 60 lines. It knows nothing about types.
"""
import collections
import pathlib
import re
import sys

import tree_sitter_swift as ts
from tree_sitter import Language, Parser

ROOT = pathlib.Path(__file__).resolve().parent.parent
PARSER = Parser(Language(ts.language()))
FILES = [f for d in ("Daubly", "Core/Sources", "Core/Tests", "DaublyTests", "DaublyUITests") for f in sorted((ROOT / d).rglob("*.swift"))]


def blank(src):
    """Strings and comments become spaces of the same length, so that brackets and commas can be counted."""
    from swift_literals import _read_string
    out, i = list(src), 0
    while i < len(src):
        if src.startswith("//", i):
            end = src.find("\n", i)
            end = len(src) if end < 0 else end
        elif src.startswith("/*", i):
            end = src.index("*/", i) + 2
        elif src[i] == '"':
            _, _, end = _read_string(src, i)
            for k in range(i + 1, end - 1):
                if out[k] != "\n":
                    out[k] = "_"
            i = end
            continue
        else:
            i += 1
            continue
        for k in range(i, end):
            if out[k] != "\n":
                out[k] = " "
        i = end
    return "".join(out)


def close(src, i):
    pairs = {"(": ")", "[": "]", "{": "}"}
    stack = [pairs[src[i]]]
    while stack:
        i += 1
        c = src[i]
        if c in pairs:
            stack.append(pairs[c])
        elif c == stack[-1]:
            stack.pop()
    return i


def split(text):
    parts, depth, start = [], 0, 0
    for i, c in enumerate(text):
        if c in "([{":
            depth += 1
        elif c in ")]}":
            depth -= 1
        elif c == "<" and re.match(r"<[A-Z\[(]", text[i:i + 2]):
            depth += 1
        elif c == ">" and i and text[i - 1] != "-" and depth and re.search(r"[\w\])?>]$", text[:i]) and "<" in text[start:i]:
            depth -= 1
        elif c == "," and depth == 0:
            parts.append(text[start:i])
            start = i + 1
    parts.append(text[start:])
    return [p.strip() for p in parts if p.strip()]


Param = collections.namedtuple("Param", "label optional closure")


def params(text):
    result = []
    for part in split(text):
        part = re.sub(r"^(@\w+(\([^)]*\))?\s+)+", "", part)
        names, _, rest = part.partition(":")
        label = names.split()[0]
        result.append(Param(None if label == "_" else label, bool(re.search(r"[^=!<>]=[^=]", rest)), "->" in rest or "@ViewBuilder" in part))
    return result


def bodies(src):
    """Yields (kind, name, start, end) of type declarations."""
    for m in re.finditer(r"\b(struct|class|enum|actor|extension)\s+([\w.]+)", src):
        brace = src.find("{", m.end())
        if brace < 0 or re.search(r"\bfunc\b|;", src[m.end():brace]) or m[2] in ("func", "var"):
            continue
        yield m[1], m[2].split(".")[-1], brace, close(src, brace)


def direct(src, start, end):
    """Body of a type with nested braces blanked, for reading its own stored properties."""
    out, i = [], start + 1
    while i < end:
        if src[i] == "{":
            stop = close(src, i)
            out.append("{" + re.sub(r"[^\n]", " ", src[i + 1:stop]) + "}")
            i = stop + 1
        else:
            out.append(src[i])
            i += 1
    return "".join(out)


inits, funcs = collections.defaultdict(list), collections.defaultdict(list)
sources = {f: blank(f.read_text()) for f in FILES}
problems = []

for file, src in sources.items():
    for m in re.finditer(r"\bfunc\s+(\w+)\s*(?:<[^(]*>)?\s*\(", src):
        funcs[m[1]].append(params(src[m.end():close(src, m.end() - 1)]))
    for kind, name, start, end in bodies(src):
        own = direct(src, start, end)
        explicit = False
        for m in re.finditer(r"\binit\??\s*(?:<[^(]*>)?\(", src[start:end]):
            at = start + m.end() - 1
            if src[start:at].count("{") - src[start:at].count("}") != 1 or src[max(0, at - 9):at].endswith((".init", "self.init")):
                continue
            inits[name].append(params(src[at + 1:close(src, at)]))
            explicit = explicit or kind != "extension"
        if kind == "struct" and not explicit:
            members = []
            for m in re.finditer(r"^[ \t]*((?:@\w+(?:\([^)]*\))?\s+)*)((?:private\(set\)\s+|private\s+|fileprivate\s+|public\s+|static\s+)*)(let|var)\s+(\w+)\s*(:[^={\n]*)?(=)?(\s*\{)?", own, re.M):
                attributes, access, word, label, kind_text, has_value, computed = m.groups()
                if "static" in access or computed and not has_value or "@Environment(" in attributes or "@ScaledMetric" in attributes:
                    continue
                if word == "let" and has_value:
                    continue
                if "private" in access and "set" not in access and (has_value or "@" in attributes):
                    if not has_value and "@FocusState" not in attributes and not (kind_text or "").strip().endswith("?"):
                        problems.append(f"{file.name}: private {label} without value blocks the memberwise init of {name}")
                    if has_value and "@" not in attributes:
                        problems.append(f"{file.name}: plain private var {label} makes the memberwise init of {name} private")
                    continue
                if "private" in access and "set" not in access:
                    problems.append(f"{file.name}: private {label} blocks the memberwise init of {name}")
                optional = bool(has_value) or (word == "var" and (kind_text or "").strip().endswith("?"))
                members.append(Param(label, optional, "->" in (kind_text or "") or "@ViewBuilder" in attributes))
            inits[name].append(members)


def matches(signature, labels, trailing):
    """labels: argument labels in order; trailing: labels of trailing closures, the first one is None."""
    position = 0
    for label in labels:
        while position < len(signature) and signature[position].label != label:
            if not signature[position].optional:
                return False
            position += 1
        if position == len(signature):
            return False
        position += 1
    for index, label in enumerate(trailing):
        while position < len(signature) and not (signature[position].closure if index == 0 else signature[position].label == label):
            if not signature[position].optional:
                return False
            position += 1
        if position == len(signature):
            return False
        position += 1
    return all(p.optional for p in signature[position:])


def check(file, src, name, open_at, candidates, what):
    end = close(src, open_at)
    labels = []
    for part in split(src[open_at + 1:end]):
        m = re.match(r"(\w+)\s*:(?!:)", part)
        labels.append(m[1] if m else None)
    trailing, i = [], end + 1
    m = re.match(r"[ \t]*\{", src[i:])
    line_start = src[src.rfind("\n", 0, open_at) + 1:open_at]
    if m and not re.search(r"\b(if|guard|while|for|switch|func|init)\b[^{]*$", line_start):
        trailing.append(None)
        i = close(src, i + m.end() - 1) + 1
        while (m := re.match(r"\s*(\w+):\s*\{", src[i:])):
            trailing.append(m[1])
            i = close(src, i + m.end() - 1) + 1
    if not any(matches(c, labels, trailing) for c in candidates):
        line = src.count("\n", 0, open_at) + 1
        want = " | ".join("(" + ", ".join((p.label or "_") + ("?" if p.optional else "") for p in c) + ")" for c in candidates)
        problems.append(f"{file.relative_to(ROOT)}:{line}: {what} {name}({', '.join(l or '_' for l in labels)}){' {…}' * len(trailing)} but declared {want}")


# Names that are also SwiftUI or Foundation functions: too many false alarms.
SHARED = {"set", "value", "frame", "text", "line", "fill", "path", "map", "button", "save", "date", "delete", "wait", "label", "launch",
          "image", "move", "open", "row", "name", "matches", "next", "symbol", "decode", "encode", "distance", "week", "add", "start", "load",
          "write", "position", "place", "sizeThatFits", "contains", "toggle", "reading", "day", "success", "list", "make", "longestGap",
          "purchase", "FlowLayout", "append", "remove", "background", "weight", "stroke", "color", "body", "content", "measure", "split", "url", "style", "easel", "finished", "unit", "inner", "tap", "mask", "draw", "blur", "convert", "progress", "components", "size", "CardBackground"}
count = 0
for file, src in sources.items():
    for m in re.finditer(r"(?<![\w.@])(?:DaublyCore\.)?([A-Z]\w+)\(", src):
        if m[1] in inits and m[1] not in SHARED and not re.search(r"\b(struct|class|enum|extension|case)\s+$", src[:m.start()][-12:]):
            count += 1
            check(file, src, m[1], m.end() - 1, inits[m[1]], "init")
    for m in re.finditer(r"(?<![\w])(\.?)(\w+)\(", src):
        if m[2] in funcs and m[2] not in SHARED and not re.search(r"\bfunc\s+$", src[:m.start()][-8:]):
            count += 1
            check(file, src, m[2], m.end() - 1, funcs[m[2]], "call")
    # Length of computed views, the usual reason for "unable to type-check in reasonable time".
    for m in re.finditer(r"\bvar\s+(\w+):\s*some\s+\w+\s*\{|\bfunc\s+(\w+)[^{\n]*->\s*some\s+View\s*\{", src):
        brace = m.end() - 1
        length = src.count("\n", brace, close(src, brace)) + 1
        if length > 60:
            problems.append(f"{file.relative_to(ROOT)}: {m[1] or m[2]} has {length} lines")
    for m in re.finditer(r"\b(?:let|var)\s+(\w+)(?:\s*:[^=\n]+)?\s*=\s*(\w+)\(", src):
        if m[1] == m[2]:
            problems.append(f"{file.relative_to(ROOT)}: {m[1]} is used inside its own initial value")

print("\n".join(problems))
print(f"{count} calls checked against {len(inits)} types and {len(funcs)} functions, {len(problems)} problems")
sys.exit(1 if problems else 0)
