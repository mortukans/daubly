#!/usr/bin/env python3
"""Lists all app languages in knownRegions of a generated project file. Works with the Python 3.9 of macOS."""
import re, sys
path = sys.argv[1]
text = open(path, encoding="utf-8").read()
regions = "".join("\t\t\t\t%s,\n" % ('"' + r + '"' if "-" in r else r) for r in ("Base", "de", "en", "es", "fr", "lv", "pl"))
new, count = re.subn(r"knownRegions = \(.*?\);", lambda _: f"knownRegions = (\n{regions}\t\t\t);", text, flags=re.S)
if count != 1: sys.exit("knownRegions not found")
open(path, "w", encoding="utf-8").write(new)
