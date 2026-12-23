"""A small reader for Swift sources: string literals with the call and argument label they stand in."""
import re


class Literal:
    def __init__(self, text, holes, callee, label, position, line, tail, offset):
        self.text, self.holes = text, holes          # text with \\(…) replaced by \x00, and the expressions
        self.callee, self.label, self.position = callee, label, position
        self.offset = offset                         # where the opening quote stands
        self.line, self.tail = line, tail            # tail: code before the literal, for messages and rules


def literals(source):
    found = []
    _scan(source, 0, len(source), found, source, 1)
    return found


def _read_string(src, i):
    """src[i] is the opening quote. Returns (text, holes with offsets, end)."""
    hashes = 0
    k = i
    while k > 0 and src[k - 1] == "#":
        hashes, k = hashes + 1, k - 1
    escape = "\\" + "#" * hashes
    multi = src.startswith('"""', i)
    close = ('"""' if multi else '"') + "#" * hashes
    i += 3 if multi else 1
    out, holes = [], []
    while not src.startswith(close, i):
        if src.startswith(escape + "(", i):
            start = i + len(escape) + 1
            end = _skip_parens(src, start)
            holes.append((start, end))
            out.append("\x00")
            i = end + 1
        elif src.startswith(escape, i):
            code = src[i + len(escape)]
            out.append({"n": "\n", "t": "\t", '"': '"', "\\": "\\"}.get(code, ""))
            i += len(escape) + 1
            if code == "u":
                end = src.index("}", i)
                out.append(chr(int(src[i + 1:end], 16)))
                i = end + 1
        else:
            out.append(src[i])
            i += 1
    return "".join(out), holes, i + len(close)


def _skip_parens(src, i):
    depth = 0
    while True:
        c = src[i]
        if c == '"':
            _, _, i = _read_string(src, i)
            continue
        if c == "(":
            depth += 1
        elif c == ")":
            if depth == 0:
                return i
            depth -= 1
        i += 1


def _scan(src, i, stop, found, whole, first_line):
    stack = [["", 0, i]]      # callee, argument index, start of the current argument
    while i < stop:
        if src.startswith("//", i):
            i = src.find("\n", i)
            if i < 0:
                return
            continue
        if src.startswith("/*", i):
            i = src.index("*/", i) + 2
            continue
        c = src[i]
        if c == '"':
            text, holes, end = _read_string(src, i)
            callee, position, start = stack[-1]
            argument = src[start:i]
            label = re.match(r"\s*([A-Za-z_]\w*)\s*:(?!:)", argument)
            tail = src[max(0, i - 90):i]
            found.append(Literal(text, [src[a:b].strip() for a, b in holes], callee, label[1] if label else None,
                                 position, whole.count("\n", 0, i) + 1, tail, i))
            for a, b in holes:
                _scan(src, a, b, found, whole, first_line)
            i = end
            continue
        if c in "([{":
            name = re.search(r"([A-Za-z_][\w.]*)$", src[:i][-60:]) if c == "(" else None
            stack.append([name[1] if name else c, 0, i + 1])
        elif c in ")]}":
            if len(stack) > 1:
                stack.pop()
        elif c == ",":
            stack[-1][1] += 1
            stack[-1][2] = i + 1
        i += 1
