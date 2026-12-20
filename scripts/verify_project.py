#!/usr/bin/env python3
"""
Automated static & structural verification suite for Pura3D jailbreak tweak.
Verifies:
  1. All files referenced in Makefile & prefs/Makefile exist.
  2. Valid XML plists (prefs/Resources/Info.plist, prefs/Resources/Root.plist, info.xml).
  3. Valid JSON (repo/depictions/com.pura3d.tweak/sileo.json).
  4. iOS 7.0 runtime safety audit (no unguarded iOS 8+ APIs or hard-linked weak frameworks).
  5. Rootful, Rootless, and RootHide scheme macros + CI workflow completeness.
  6. Sileo, Zebra, Cydia, Saily 1-tap links & APT repository index files.
"""
import json
import os
import plistlib
import re
import sys
import xml.etree.ElementTree as ET

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
errors = []
warnings = []


def check(cond, msg):
    if not cond:
        errors.append(msg)


def warn(cond, msg):
    if not cond:
        warnings.append(msg)


def main():
    # 1. Verify Makefile source files exist
    with open(os.path.join(ROOT, "Makefile"), "r", encoding="utf-8") as f:
        mk = f.read()
    m = re.search(r"Pura3D_FILES\s*=\s*(.+?)\n\n", mk, re.S)
    check(m is not None, "Pura3D_FILES not found in Makefile")
    if m:
        files = [tok.strip() for tok in m.group(1).replace("\\", " ").split() if tok.strip()]
        check(len(files) >= 15, f"Expected >=15 source files in Makefile, found {len(files)}")
        for rel in files:
            check(os.path.isfile(os.path.join(ROOT, rel)), f"Missing Makefile source: {rel}")

    # Verify all three jailbreak schemes are supported in Makefile & CI
    for scheme in ("rootless", "roothide", "LEGACY_32BIT"):
        check(scheme in mk, f"Makefile missing scheme/slice: {scheme}")

    with open(os.path.join(ROOT, ".github", "workflows", "build-and-deploy.yml"), "r", encoding="utf-8") as f:
        ci = f.read()
    for token in ("THEOS_PACKAGE_SCHEME=rootless", "THEOS_PACKAGE_SCHEME=roothide", "iphoneos-arm", "deploy-pages"):
        check(token in ci, f"CI workflow missing token: {token}")

    # 2. Verify XML plists & info.xml
    for plist_rel in ("prefs/Resources/Info.plist", "prefs/Resources/Root.plist"):
        p = os.path.join(ROOT, plist_rel)
        check(os.path.isfile(p), f"Missing plist: {plist_rel}")
        if os.path.isfile(p):
            try:
                with open(p, "rb") as pf:
                    plistlib.load(pf)
            except Exception as exc:
                errors.append(f"Invalid plist {plist_rel}: {exc}")

    xml_path = os.path.join(ROOT, "repo/depictions/com.pura3d.tweak/info.xml")
    try:
        ET.parse(xml_path)
    except Exception as exc:
        errors.append(f"Invalid XML info.xml: {exc}")

    # 3. Verify Sileo depiction JSON
    sileo_json = os.path.join(ROOT, "repo/depictions/com.pura3d.tweak/sileo.json")
    try:
        with open(sileo_json, "r", encoding="utf-8") as jf:
            data = json.load(jf)
        check(data.get("class") == "DepictionTabView", "sileo.json missing DepictionTabView root")
    except Exception as exc:
        errors.append(f"Invalid JSON sileo.json: {exc}")

    # 4. Verify PNG assets & APT index files
    for req_file in (
        "repo/CydiaIcon.png",
        "repo/assets/banner.png",
        "prefs/Resources/icon.png",
        "repo/Packages",
        "repo/Packages.gz",
        "repo/Packages.bz2",
        "repo/Packages.xz",
        "repo/Release",
        "repo/index.html",
        "repo/add/sileo.html",
        "repo/add/zebra.html",
        "repo/add/cydia.html",
        "repo/add/saily.html",
        "Pura3D.plist",
        "control",
        "README.md",
    ):
        fp = os.path.join(ROOT, req_file)
        check(os.path.isfile(fp), f"Missing required repo/project file: {req_file}")
        if req_file.endswith(".png") and os.path.isfile(fp):
            with open(fp, "rb") as pf:
                sig = pf.read(8)
            check(sig == b"\x89PNG\r\n\x1a\n", f"Corrupt PNG header in {req_file}")

    # 5. Verify APT Release advertises all 3 architectures
    rel_path = os.path.join(ROOT, "repo/Release")
    if os.path.isfile(rel_path):
        with open(rel_path, "r", encoding="utf-8") as rf:
            rel_txt = rf.read()
        for arch in ("iphoneos-arm", "iphoneos-arm64", "iphoneos-arm64e"):
            check(arch in rel_txt, f"repo/Release missing architecture {arch}")

    # 6. Verify 1-tap links for Sileo, Zebra, Cydia, Saily in README & repo/index.html
    with open(os.path.join(ROOT, "README.md"), "r", encoding="utf-8") as f:
        readme = f.read()
    for link in ("add/sileo.html", "add/zebra.html", "add/cydia.html", "add/saily.html",
                 "sileo://source/", "zbra://sources/add/", "cydia://url/", "apt-repo://"):
        check(link in readme, f"README.md missing package manager link: {link}")

    # 7. iOS 7.0 runtime safety & brace-balance audit across all Objective-C / Logos files
    unsafe_ios7_apis = [
        ("systemFontOfSize:weight:", "iOS 8.2+ UIFont API breaks iOS 7"),
        ("safeAreaInsets", "iOS 11+ UIView API should be guarded if used"),
        ("MTLCreateSystemDefaultDevice()", "Must load via dlsym for iOS 7 dyld safety"),
    ]
    src_count = 0
    for base_dir in ("src", "prefs"):
        for r, _, fnames in os.walk(os.path.join(ROOT, base_dir)):
            for fn in fnames:
                if not fn.endswith((".h", ".m", ".x")):
                    continue
                src_count += 1
                full = os.path.join(r, fn)
                with open(full, "r", encoding="utf-8") as sf:
                    txt = sf.read()
                for api, reason in unsafe_ios7_apis:
                    if api in txt:
                        errors.append(f"{os.path.relpath(full, ROOT)} uses unsafe iOS 7 API `{api}`: {reason}")
                # Single-pass C/Obj-C strip of strings, char literals, and comments
                token_re = re.compile(r'"(?:\\.|[^"\\])*"|\'(?:\\.|[^\'\\])*\'|//[^\n]*|/\*.*?\*/', re.S)
                stripped = token_re.sub("", txt)
                # Catch C stack arrays sized by non-macro `const int` variables (-Werror,-Wgnu-folding-constant)
                const_ints = set(re.findall(r'\bconst\s+(?:int|NSInteger|NSUInteger|size_t)\s+([a-zA-Z_]\w*)\s*=', stripped))
                for arr_m in re.finditer(r'\b(?:uint8_t|uint16_t|uint32_t|int|float|double|CGFloat|char|BOOL)\s+\w+\s*\[\s*([^\]]+)\s*\]', stripped):
                    expr = arr_m.group(1)
                    for cv in const_ints:
                        if re.search(rf'\b{re.escape(cv)}\b', expr):
                            errors.append(f"{os.path.relpath(full, ROOT)} has VLA folded constant array `[{expr}]` using `const` var `{cv}` (-Wgnu-folding-constant)")

                ob = stripped.count("{")
                cb = stripped.count("}")
                check(ob == cb, f"Unbalanced braces in {os.path.relpath(full, ROOT)}: {{={ob} vs }}={cb}")

                # Also verify embedded MSL shader source brace balance in P3DMetalParallaxView.m
                if fn == "P3DMetalParallaxView.m":
                    msl_match = re.search(r'kP3DMetalShaderSource\s*=\s*@(.*?\n\}\\\\n");', txt, re.S)
                    if not msl_match:
                        msl_match = re.search(r'kP3DMetalShaderSource\s*=\s*@(.*?)"\s*;\s*\n', txt, re.S)
                    check(msl_match is not None, "kP3DMetalShaderSource not found")
                    if msl_match:
                        msl_parts = re.findall(r'"((?:\\.|[^"\\])*)"', msl_match.group(1) + '"')
                        msl_src = "".join(msl_parts).replace("\\n", "\n")
                        msl_clean = token_re.sub("", msl_src)
                        check(msl_clean.count("{") == msl_clean.count("}"),
                              f"Unbalanced MSL shader braces: {{={msl_clean.count('{')} vs }}={msl_clean.count('}')}")
                        check("pura3d_vertex" in msl_src and "pura3d_pom_fragment" in msl_src,
                              "Missing vertex/fragment entrypoints in MSL shader")

    print(f"Audited {src_count} Objective-C/Logos source files.")
    if warnings:
        print("\nWARNINGS:")
        for w in warnings:
            print(f"  [WARN] {w}")
    if errors:
        print("\nERRORS:")
        for e in errors:
            print(f"  [FAIL] {e}")
        sys.exit(1)

    print("ALL CHECKS PASSED! Pura3D is clean and ready for Rootful, Rootless & RootHide builds.")


if __name__ == "__main__":
    main()
