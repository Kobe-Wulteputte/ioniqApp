#!/usr/bin/env python3
"""Check that every translated text exists in every language, with matching placeholders.

UI:      tr("English") / t("English") in ui/*.qml  <->  ui/lang_<code>.js
Backend: msg <key> in backend/*.sh                 <->  backend/lang_<code>.txt
"""
import json
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
errors = []


def compare(name, reference, catalog, placeholder):
    for key in reference.keys() - catalog.keys():
        errors.append(f"{name}: missing {key!r}")
    for key in catalog.keys() - reference.keys():
        errors.append(f"{name}: unused {key!r}")
    for key in reference.keys() & catalog.keys():
        if not catalog[key].strip():
            errors.append(f"{name}: empty {key!r}")
        if placeholder(reference[key]) != placeholder(catalog[key]):
            errors.append(f"{name}: placeholders differ in {key!r}")


def no_duplicates(name):
    def hook(pairs):
        result = {}
        for key, value in pairs:
            if key in result:
                errors.append(f"{name}: duplicate {key!r}")
            result[key] = value
        return result
    return hook


def load_js(path):
    body = re.search(r"var strings = (\{.*\});", path.read_text("utf-8"), re.S)[1]
    return json.loads(body, object_pairs_hook=no_duplicates(path.name))


def load_txt(path):
    pairs = [line.split("=", 1) for line in path.read_text("utf-8").splitlines()
             if line and not line.startswith("#")]
    for key, value in pairs:
        if '"' in value or "\\" in value:
            errors.append(f"{path.name}: double quote or backslash in {key!r} would break the JSON reply")
    return no_duplicates(path.name)(pairs)


# UI: the English texts are the keys
qml = "".join(p.read_text("utf-8") for p in sorted((ROOT / "ui").glob("*.qml")))
qml = re.sub(r"^\s*//.*$", "", qml, flags=re.M)  # examples in comments are not texts
ui = {json.loads(s) for s in re.findall(r'\bt(?:r)?\(\s*("(?:[^"\\]|\\.)*")', qml)}
ui |= {json.loads(s) for s in re.findall(r'\blabel: ("(?:[^"\\]|\\.)*"), +sub:', qml)}
ui_files = {p.stem[5:]: load_js(p) for p in sorted((ROOT / "ui").glob("lang_*.js"))}
# Boot logo names are optional in catalogs (brand names stay as they are)
optional = {json.loads(s) for s in re.findall(r'\blabel: ("(?:[^"\\]|\\.)*"), +sub:', qml)}
for code, catalog in ui_files.items():
    reference = {k: k for k in ui if k not in optional or k in catalog}
    compare(f"ui/lang_{code}.js", reference, catalog, lambda t: sorted(re.findall(r"%[1-9]", t)))

# Backend: lang_en.txt is the reference
sh = "".join(p.read_text("utf-8") for p in sorted((ROOT / "backend").glob("*.sh"))
             if p.name != "ioniq-lang.sh")
used = set(re.findall(r"\$\(msg (\w+)", sh))
sh_files = {p.stem[5:]: load_txt(p) for p in sorted((ROOT / "backend").glob("lang_*.txt"))}
english = sh_files["en"]
compare("backend/lang_en.txt", {k: english.get(k, "") for k in used}, english,
        lambda t: re.findall(r"%.", t))
for code, catalog in sh_files.items():
    compare(f"backend/lang_{code}.txt", english, catalog, lambda t: re.findall(r"%.", t))

# Both sides and the Settings menu must offer the same languages
listed = set(re.findall(r'\{ code: "(\w+)"', (ROOT / "ui/I18n.js").read_text("utf-8")))
if not listed == set(sh_files) == set(ui_files) | {"en"}:
    errors.append(f"languages differ: I18n.js {sorted(listed)}, ui {sorted(ui_files)}, backend {sorted(sh_files)}")

if errors:
    print("\n".join(sorted(set(errors))), file=sys.stderr)
    sys.exit(1)
print(f"i18n OK: {', '.join(sorted(listed))} ({len(ui)} UI texts, {len(english)} backend texts)")
