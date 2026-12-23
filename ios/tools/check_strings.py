#!/usr/bin/env python3
"""Proves that every text in the Swift sources exists in every language of the string catalog.
usage: python3 tools/check_strings.py [--keys]
 1. extracts all localisation keys (String(localized:), Text, Button, Label, titles, LocalizedStringKey parameters)
 2. each key must be in Localizable.xcstrings, translated in every language, with the plural forms the language needs
 3. format specifiers of source and translation must match; catalog keys nobody uses are reported
 4. literals that look like prose but are not localised are reported
 5. InfoPlist.xcstrings must cover every usage description of project.yml
"""
import json
import pathlib
import re
import sys

from swift_literals import literals

ROOT = pathlib.Path(__file__).resolve().parent.parent
LANGUAGES = ["de", "fr", "es", "lv", "pl"]
PLURALS = {"en": {"one", "other"}, "lv": {"zero", "one", "other"}, "de": {"one", "other"}, "fr": {"one", "other"},
           "es": {"one", "other"}, "pl": {"one", "few", "many", "other"}}

# Interpolations that are String in the sources. Everything else is an Int.
TEXTS = re.compile(r"displayPrice|title|PaintText|Formats|monthly$|^number$|size$|formatted|Name")
# Keys with a number that never changes the words around it.
NO_PLURAL = {"Number %lld is done", "That is number %lld", "Number %lld, %@", "Number %lld is on your brush. Paint three areas.", "Painted %lld of %lld",
             "Sheet %lld of %lld, row %lld, column %lld", "About %lld min"}

# Calls whose unlabelled argument at the given positions is a LocalizedStringKey.
KEY_POSITIONS = {"Text": {0}, "Button": {0}, "Label": {0}, "Toggle": {0}, "TextField": {0}, "alert": {0}, "confirmationDialog": {0}, "row": {1}, "item": {1}}
# Labels of LocalizedStringKey parameters of the app's own views.
KEY_LABELS = {"ButtonLabel": {"title"}, "CircleButton": {"label"}, "MessageView": {"title", "message", "primary"}, "Fact": {"text"}, "SettingsGroup": {"title"},
              "SettingsLine": {"title"}, "SettingsMenu": {"title"}, "SettingsSwitch": {"title"}, "action": {"title"}, "StudioSlider": {"title"}, "PaintSlider": {"label"},
              "PhotoPickerButton": {"title"}, "ChoiceRow": {"title"}, "BenefitRow": {"text"}, "PlanRow": {"title", "price", "note"}, "Notice": {"title"}, "WayOut": {"title"}, "String": {"localized"}}
# Prose that must not be translated.
FIXED = {"Daubly", "Daubly Pro", "Pro"}
# Keys built at run time from ids.
DYNAMIC = re.compile(r"^(paint|basic|picture)\.[a-z0-9_]+$")


def is_key(item, source, offset):
    if re.search(r"[=!]=\s*$", item.tail):
        return False
    name = item.callee.split(".")[-1]
    if item.label:
        return item.label in KEY_LABELS.get(name, ())
    if item.position in KEY_POSITIONS.get(name, ()):
        return True
    # Inside a property or function that returns a LocalizedStringKey, or assigned to one.
    head = source[:offset]
    if re.search(r"restoreText = await [^\n]*$|restoreText: LocalizedStringKey = $", head):
        return True
    blocks = list(re.finditer(r"(?::|->)\s*LocalizedStringKey\??\s*\{", head))
    if not blocks or not re.search(r"(?:return|[?:])\s*$", head[-40:]):
        return False
    body = re.sub(r'"(?:[^"\\]|\\.)*"', "", head[blocks[-1].end():])
    return body.count("}") <= body.count("{")


def key_of(item):
    parts = item.text.replace("%", "%%").split("\x00") if item.holes else [item.text]
    out = parts[0]
    for hole, rest in zip(item.holes, parts[1:]):
        out += ("%@" if TEXTS.search(hole) else "%lld") + rest
    return out


def specifiers(text):
    found = []
    for index, kind in re.findall(r"%(?:(\d+)\$)?(@|lld|lf)", text.replace("%%", "")):
        found.append((int(index) if index else len(found) + 1, kind))
    return sorted(found)


def values(localization):
    if "substitutions" in localization:
        # Put each plural form back into its sentence, with the position of the number.
        whole = localization["stringUnit"]["value"]
        ((name, part),) = localization["substitutions"].items()
        number = f"%{part['argNum']}$lld"
        return {form: whole.replace(f"%#@{name}@", unit["stringUnit"]["value"]).replace("%arg", number)
                for form, unit in part["variations"]["plural"].items()}
    if "stringUnit" in localization:
        return {"": localization["stringUnit"]["value"]}
    return {name: unit["stringUnit"]["value"] for name, unit in localization["variations"]["plural"].items()}


def looks_like_prose(item):
    text = item.text.replace("\x00", "")
    return bool(re.search(r"[a-z]{2,} [a-z]{2,}|^[A-Z][a-z]{2,}", text))


def main():
    problems, used = [], {}
    for file in sorted((ROOT / "Daubly").rglob("*.swift")):
        if file.name in ("DemoData.swift", "LaunchOptions.swift"):
            continue
        source = file.read_text()
        for item in literals(source):
            where = f"{file.relative_to(ROOT)}:{item.line}"
            if is_key(item, source, item.offset):
                if re.search(r"[^\W\d_]", item.text.replace("\x00", "")):
                    used.setdefault(key_of(item), where)
            elif looks_like_prose(item) and item.text not in FIXED and item.label not in ("verbatim", "systemName", "systemImage") \
                    and item.callee not in ("Color", "UIColor", "UIFont") and "case" != item.tail.split()[-1:][0:1]:
                print(f"note  not localised  {where}: {item.text!r}")
    if "--keys" in sys.argv:
        print("\n".join(sorted(used)))
        return 0

    catalog = json.loads((ROOT / "Daubly/Resources/Localizable.xcstrings").read_text())["strings"]
    for key, where in sorted(used.items()):
        if key not in catalog:
            problems.append(f"missing key {key!r} ({where})")
            continue
        entry = catalog[key].get("localizations", {})
        needs_plural = "%lld" in key and key not in NO_PLURAL
        for language in (["en"] if needs_plural else []) + LANGUAGES:
            if language not in entry:
                problems.append(f"{language} is missing for {key!r}")
                continue
            texts = values(entry[language])
            if needs_plural and set(texts) != PLURALS[language]:
                problems.append(f"{language} plural forms {sorted(texts)} for {key!r}")
            for form, text in texts.items():
                if not text.strip():
                    problems.append(f"{language} is empty for {key!r}")
                # "One day" may leave the number out, nothing else may.
                missing = [s for s in specifiers(key) if s not in specifiers(text)]
                extra = [s for s in specifiers(text) if s not in specifiers(key)]
                if extra or (missing and not (form in ("one", "zero") and all(kind == "lld" for _, kind in missing))):
                    problems.append(f"{language} {form} specifiers of {text!r} do not match {key!r}")
    from build_strings import dynamic_keys
    wanted = set(dynamic_keys())
    problems += [f"missing key {key!r}" for key in sorted(wanted - set(catalog))]
    for key in sorted(wanted & set(catalog)):
        problems += [f"{language} is missing for {key!r}" for language in ["en"] + LANGUAGES if language not in catalog[key].get("localizations", {})]
    unused = sorted(set(catalog) - set(used) - wanted)
    problems += [f"unused key {key!r}" for key in unused]

    info = json.loads((ROOT / "Daubly/Resources/InfoPlist.xcstrings").read_text())["strings"]
    for name in re.findall(r"^\s+(NS\w+UsageDescription):", (ROOT / "project.yml").read_text(), re.M):
        for language in LANGUAGES:
            if language not in info.get(name, {}).get("localizations", {}):
                problems.append(f"InfoPlist {name} is missing {language}")

    print("\n".join(problems))
    print(f"{len(used)} keys used, {len(catalog)} in the catalog, {len(LANGUAGES)} translations each, {len(problems)} problems")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
