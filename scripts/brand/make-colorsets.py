#!/usr/bin/env python3
"""Generate asset-catalog color sets from docs/brand-tokens.json.

Run from the repo root: python3 scripts/brand/make-colorsets.py && xcodegen generate
AccentColor goes at the catalog root (global tint); all others under Brand/.
"""
import json
import os
import shutil

TOKENS = "docs/brand-tokens.json"
CATALOG = "LifeCycle/Assets.xcassets"
BRAND_DIR = os.path.join(CATALOG, "Brand")
INFO = {"author": "xcode", "version": 1}


def components(hex_):
    h = hex_.lstrip("#")
    r, g, b = (f"0x{h[i:i + 2].upper()}" for i in (0, 2, 4))
    return {"color-space": "srgb", "components": {"alpha": "1.000", "red": r, "green": g, "blue": b}}


def colorset(token):
    return {
        "colors": [
            {"idiom": "universal", "color": components(token["any"]["hex"])},
            {"idiom": "universal", "color": components(token["dark"]["hex"]),
             "appearances": [{"appearance": "luminosity", "value": "dark"}]},
        ],
        "info": INFO,
    }


def write(path, obj):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as f:
        json.dump(obj, f, indent=2)
        f.write("\n")


def main():
    colors = json.load(open(TOKENS))["colors"]
    shutil.rmtree(BRAND_DIR, ignore_errors=True)
    write(os.path.join(BRAND_DIR, "Contents.json"), {"info": INFO})
    for name, token in colors.items():
        folder = CATALOG if name == "AccentColor" else BRAND_DIR
        write(os.path.join(folder, f"{name}.colorset", "Contents.json"), colorset(token))
        print(f"{name}: {token['any']['hex']} / {token['dark']['hex']}")


if __name__ == "__main__":
    main()
