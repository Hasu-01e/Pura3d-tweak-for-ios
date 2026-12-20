#!/usr/bin/env python3
"""
Stamp your GitHub username & repository name across all Pura3D links,
depictions, one-tap Sileo/Zebra/Cydia/Saily redirect pages, and metadata.

Usage:
    python scripts/configure_repo.py <github_username> <repo_name>
"""
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

TARGET_FILES = [
    "README.md",
    "control",
    "prefs/P3DRootListController.m",
    "repo/index.html",
    "repo/add/sileo.html",
    "repo/add/zebra.html",
    "repo/add/cydia.html",
    "repo/add/saily.html",
    "repo/depictions/com.pura3d.tweak/sileo.json",
    "repo/depictions/com.pura3d.tweak/info.xml",
    "repo/depictions/com.pura3d.tweak/index.html",
]


def main():
    if len(sys.argv) < 3:
        print("Usage: python scripts/configure_repo.py <github_username> <repo_name>")
        sys.exit(1)

    owner = sys.argv[1].strip()
    repo = sys.argv[2].strip()
    pages_url = f"https://{owner}.github.io/{repo}/"
    gh_url = f"https://github.com/{owner}/{repo}"

    updated = 0
    for rel in TARGET_FILES:
        path = os.path.join(ROOT, rel)
        if not os.path.isfile(path):
            continue
        with open(path, "r", encoding="utf-8") as f:
            original = f.read()
        replaced = (
            original
            .replace("https://USERNAME.github.io/REPO/", pages_url)
            .replace("https://USERNAME.github.io/REPO", pages_url.rstrip("/"))
            .replace("https://github.com/USERNAME/REPO", gh_url)
            .replace("USERNAME/REPO", f"{owner}/{repo}")
        )
        if replaced != original:
            with open(path, "w", encoding="utf-8", newline="\n") as f:
                f.write(replaced)
            updated += 1
            print(f"Updated: {rel}")

    print(f"\nDone! Configured {updated} files for:")
    print(f"  GitHub Repo : {gh_url}")
    print(f"  APT Repo URL: {pages_url}")
    print(f"  Sileo       : sileo://source/{pages_url}")
    print(f"  Zebra       : zbra://sources/add/{pages_url}")
    print(f"  Cydia       : cydia://url/https://cydia.saurik.com/api/share#?source={pages_url}")
    print(f"  Saily       : apt-repo://{pages_url}")


if __name__ == "__main__":
    main()
