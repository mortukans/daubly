#!/usr/bin/env python3
"""Builds Localizable.xcstrings and InfoPlist.xcstrings from strings.txt, strings_plural.txt, reference/paint_names.py and picture_titles.json.
usage: python3 tools/build_strings.py
Columns are separated by " ¦ ". Edit the text files, not the catalogs, then run tools/check_strings.py."""
import json
import pathlib
import re
import sys

HERE = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / "reference"))
from paint_names import BASICS, NAMES

OUT = HERE.parent / "Daubly/Resources"
LANGUAGES = ["de", "fr", "es", "lv", "pl"]
FORMS = {"en": ["one", "other"], "lv": ["zero", "one", "other"], "de": ["one", "other"], "fr": ["one", "other"],
         "es": ["one", "other"], "pl": ["one", "few", "many", "other"]}
INFO = {
    "NSPhotoLibraryAddUsageDescription": (
        "Daubly saves your finished pictures and time-lapse videos to your photo library.",
        "Daubly sichert deine fertigen Bilder und Zeitraffer-Videos in deiner Fotomediathek.",
        "Daubly enregistre vos tableaux terminés et vos time-lapses dans votre photothèque.",
        "Daubly guarda tus cuadros terminados y tus time-lapses en tu fototeca.",
        "Daubly saglabā pabeigtās gleznas un paātrinātos video tavā fotoattēlu bibliotēkā.",
        "Daubly zapisuje gotowe obrazy i filmy poklatkowe w twojej bibliotece zdjęć."),
    "NSUserTrackingUsageDescription": (
        "Your choice helps show ads that fit you and keeps the free version going. Your photos and paintings are never shared.",
        "Deine Auswahl hilft, passende Werbung zu zeigen, und erhält die Gratisversion. Deine Fotos und Bilder werden nie weitergegeben.",
        "Votre choix permet d’afficher des pubs adaptées et de faire vivre la version gratuite. Vos photos et tableaux ne sont jamais partagés.",
        "Tu elección ayuda a mostrar anuncios adecuados y mantiene la versión gratuita. Tus fotos y cuadros nunca se comparten.",
        "Tava izvēle palīdz rādīt piemērotas reklāmas un uztur bezmaksas versiju. Tavi fotoattēli un gleznas nekad netiek nodoti citiem.",
        "Twój wybór pomaga pokazywać dopasowane reklamy i utrzymać darmową wersję. Twoje zdjęcia i obrazy nigdy nie są udostępniane."),
}


def unit(value):
    return {"stringUnit": {"state": "translated", "value": value}}


def rows(name, width):
    for number, line in enumerate((HERE / name).read_text(encoding="utf-8").splitlines(), 1):
        if not line.strip() or line.startswith("# "):
            continue
        cells = [cell.strip() for cell in line.split(" ¦ ")]
        assert len(cells) == width, f"{name}:{number} has {len(cells)} columns instead of {width}: {line[:60]}"
        yield cells


def plural(key, language, text):
    """One number: the whole sentence varies. More arguments: only the part in braces does, as a substitution."""
    before, forms, after = re.fullmatch(r"(.*?)\{(.*)\}(.*)", text).groups()
    parts = forms.split("|")
    assert len(parts) == len(FORMS[language]), f"{language} needs {len(FORMS[language])} forms: {text}"
    kinds = re.findall(r"%(@|lld)", key)
    if kinds == ["lld"]:
        return {"variations": {"plural": {name: unit((before + part + after).replace("%arg", "%lld")) for name, part in zip(FORMS[language], parts)}}}
    return {**unit(f"{before}%#@count@{after}"),
            "substitutions": {"count": {"argNum": kinds.index("lld") + 1, "formatSpecifier": "lld", "variations": {
                "plural": {name: unit(part) for name, part in zip(FORMS[language], parts)}}}}}


def titles():
    """picture id -> texts, written by tools/make_pictures.py."""
    path = HERE / "picture_titles.json"
    return json.loads(path.read_text(encoding="utf-8")) if path.exists() else {}


def dynamic():
    """Keys that the app builds from ids."""
    for name in NAMES:
        yield "paint." + name[0], dict(zip(["en"] + LANGUAGES, [name[2], name[3], name[4], name[5], name[6], name[7]]))
    for name, texts in BASICS.items():
        yield "basic." + name, dict(zip(["en"] + LANGUAGES, texts))
    for name, texts in titles().items():
        yield "picture." + name, texts


def dynamic_keys():
    return [key for key, _ in dynamic()]


def main():
    strings = {}
    for key, *texts in rows("strings.txt", 6):
        assert key not in strings, f"twice: {key}"
        strings[key] = {"localizations": {language: unit(text) for language, text in zip(LANGUAGES, texts)}}
    for key, *texts in rows("strings_plural.txt", 7):
        strings[key] = {"localizations": {language: plural(key, language, text) for language, text in zip(["en"] + LANGUAGES, texts)}}
    for key, texts in dynamic():
        strings[key] = {"extractionState": "manual", "localizations": {language: unit(text) for language, text in texts.items()}}
    write("Localizable.xcstrings", strings)
    info = {"CFBundleDisplayName": {"shouldTranslate": False, "localizations": {"en": unit("Daubly")}}}
    for key, texts in INFO.items():
        info[key] = {"localizations": {language: unit(text) for language, text in zip(["en"] + LANGUAGES, texts)}}
    write("InfoPlist.xcstrings", info)
    print(f"{len(strings)} strings in {len(LANGUAGES) + 1} languages")


def write(name, strings):
    document = {"sourceLanguage": "en", "strings": dict(sorted(strings.items())), "version": "1.0"}
    (OUT / name).write_text(json.dumps(document, ensure_ascii=False, indent=2, separators=(",", " : ")) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
