#!/usr/bin/env python3
"""Checks AppStore/localized-metadata.json against App Store Connect field limits."""
import json, pathlib, sys

LIMITS = {"name": 30, "subtitle": 30, "promotionalText": 170, "description": 4000, "whatsNew": 4000}
LOCALES = ["zh-Hans", "ja", "ru", "pl", "es-ES", "it", "fr-FR", "uk", "vi", "de-DE", "da", "sv", "no", "hi"]

data = json.loads((pathlib.Path(__file__).parent / "localized-metadata.json").read_text())
failed = False
print(f"{'locale':8} {'name':>5} {'sub':>4} {'kw(B)':>6} {'promo':>6} {'desc':>5} {'new':>5}  status")
for locale in LOCALES:
    entry = data.get(locale)
    problems = []
    if entry is None:
        problems.append("missing locale")
        entry = {}
    for field, limit in LIMITS.items():
        value = entry.get(field, "")
        if not value:
            problems.append(f"{field} empty")
        elif len(value) > limit:
            problems.append(f"{field} {len(value)}>{limit}")
    keywords = entry.get("keywords", "")
    kw_bytes = len(keywords.encode("utf-8"))
    if kw_bytes > 100:
        problems.append(f"keywords {kw_bytes}B>100")
    if "Nothing" not in entry.get("name", ""):
        problems.append("name lacks 'Nothing'")
    failed |= bool(problems)
    print(f"{locale:8} {len(entry.get('name','')):>5} {len(entry.get('subtitle','')):>4} {kw_bytes:>6} "
          f"{len(entry.get('promotionalText','')):>6} {len(entry.get('description','')):>5} "
          f"{len(entry.get('whatsNew','')):>5}  {'OK' if not problems else '; '.join(problems)}")
extra = set(data) - set(LOCALES)
if extra:
    print("unexpected locales:", sorted(extra)); failed = True
print("limits: name<=30 subtitle<=30 keywords<=100 bytes promo<=170 description<=4000 whatsNew<=4000")
print("FAIL" if failed else "ALL OK")
sys.exit(1 if failed else 0)
