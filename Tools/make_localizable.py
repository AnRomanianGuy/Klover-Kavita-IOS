#!/usr/bin/env python3
"""Builds Klover/Localizable.xcstrings from the strings the Swift code uses (the compiler's .stringsdata files) and the
Android app's English and Romanian strings, matched by their English text.

usage: make_localizable.py <android res dir> <derived data Objects-normal dir> <out.xcstrings> [extra.json]
extra.json maps an English key to its Romanian text, for the strings Android does not have."""
import glob, json, re, sys, unicodedata
from xml.etree import ElementTree as ET

res, objects, out = sys.argv[1], sys.argv[2], sys.argv[3]
extra = json.load(open(sys.argv[4])) if len(sys.argv) > 4 else {}

def read(folder):
    strings, plurals = {}, {}
    for path in sorted(glob.glob(f"{res}/{folder}/*.xml")):
        for el in ET.parse(path).getroot():
            if el.tag == "string":
                strings[el.get("name")] = unescape("".join(el.itertext()))
            elif el.tag == "plurals":
                plurals[el.get("name")] = {i.get("quantity"): unescape("".join(i.itertext())) for i in el}
    return strings, plurals

def unescape(s):
    return s.replace("\\'", "'").replace('\\"', '"').replace("\\n", "\n").replace("\\@", "@").replace("&lt;", "<").replace("&gt;", ">").replace("&amp;", "&")

PLACEHOLDER = re.compile(r"%(?:\d+\$)?(?:lld|ld|d|@|s|f|\.\d+f|\.\dg)|%%")

def norm(s):
    s = s.replace("’", "'").replace("‘", "'").replace("“", '"').replace("”", '"').replace("…", "").replace("...", "")
    s = PLACEHOLDER.sub("%", s)
    s = unicodedata.normalize("NFKD", s)
    s = re.sub(r"[^\w%]+", " ", s.lower())
    return re.sub(r"\s+", " ", s).strip()

en_s, en_p = read("values")
ro_s, ro_p = read("values-ro")

by_en = {}
for name, text in en_s.items():
    if name in ro_s: by_en.setdefault(norm(text), ro_s[name])
plural_by_en = {}
for name, forms in en_p.items():
    ro = ro_p.get(name)
    if not ro: continue
    for q, text in forms.items():
        by_en.setdefault(norm(text), ro.get(q) or ro.get("other"))
    if "other" in forms:
        plural_by_en[norm(forms["other"])] = ro

keys = {}
for f in glob.glob(f"{objects}/*.stringsdata"):
    data = json.load(open(f))
    for items in data.get("tables", {}).get("Localizable", []) and [data["tables"]["Localizable"]] or []:
        for item in items:
            keys[item["key"]] = True

def to_swift_placeholders(ro, key):
    """Android's %1$d / %s become the Swift key's own placeholders, in order."""
    swift = re.findall(r"%(?:lld|@|f|\.\d+f)", key)
    i = 0
    def sub(m):
        nonlocal i
        token = m.group(0)
        if token == "%%": return token
        pos = re.match(r"%(\d+)\$", token)
        n = int(pos.group(1)) - 1 if pos else i
        i += 1
        kind = swift[n] if n < len(swift) else "%lld"
        return f"%{n + 1}${kind[1:]}" if len(swift) > 1 else kind
    return PLACEHOLDER.sub(sub, ro)

catalog, missing = {}, []
for key in sorted(keys):
    n = norm(key)
    ro = extra.get(key) or by_en.get(n)
    entry = {}
    if key in extra or n in by_en:
        if "%lld" in key and n in plural_by_en:
            forms = plural_by_en[n]
            variations = {q: {"stringUnit": {"state": "translated", "value": to_swift_placeholders(forms[q], key)}} for q in ("one", "few", "other") if q in forms}
            entry = {"localizations": {"ro": {"variations": {"plural": variations}}}}
        else:
            entry = {"localizations": {"ro": {"stringUnit": {"state": "translated", "value": to_swift_placeholders(ro, key)}}}}
    else:
        missing.append(key)
    catalog[key] = entry
json.dump({"sourceLanguage": "en", "strings": catalog, "version": "1.0"}, open(out, "w"), ensure_ascii=False, indent=2, sort_keys=True)
print(f"{len(keys)} keys, {len(keys) - len(missing)} translated, {len(missing)} missing")
open(out + ".missing.txt", "w").write("\n".join(missing))
