#!/usr/bin/env python3
"""Merge scripts/tr-strings.json (English key -> Turkish) into Localizable.xcstrings."""
import json, os, sys
root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
cat_path = os.path.join(root, "boringNotch", "Localizable.xcstrings")
tr = json.load(open(os.path.join(root, "scripts", "tr-strings.json"), encoding="utf-8"))
cat = json.load(open(cat_path, encoding="utf-8"))
added = updated = kept = 0
for key, value in tr.items():
    entry = cat["strings"].setdefault(key, {})
    locs = entry.setdefault("localizations", {})
    if "tr" in locs and key not in ("Notifications", "Clear", "Weather", "Music", "Timer"):
        kept += 1
        continue
    if "tr" in locs: updated += 1
    else: added += 1
    locs["tr"] = {"stringUnit": {"state": "translated", "value": value}}
json.dump(cat, open(cat_path, "w", encoding="utf-8"), ensure_ascii=False, indent=2, separators=(",", " : "))
print(f"added {added}, updated {updated}, kept existing {kept}")
