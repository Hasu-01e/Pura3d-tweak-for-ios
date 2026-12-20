#!/usr/bin/env python3
"""
Pure-Python Universal APT Repository Generator for Sileo, Zebra, Cydia & Saily.
Supports multi-architecture jailbreak repos:
  - iphoneos-arm    (Rootful,  iOS 7.0 -> iOS 16.x)
  - iphoneos-arm64  (Rootless, iOS 15.0 -> iOS 27.2 beta 1-2)
  - iphoneos-arm64e (RootHide, iOS 15.0 -> iOS 27.2 beta 1-2)

Works on Windows, macOS, and Linux without dpkg-scanpackages.
"""
import bz2
import gzip
import hashlib
import io
import lzma
import os
import subprocess
import tarfile
from datetime import datetime, timezone

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
REPO_DIR = os.path.join(ROOT, "repo")
DEBS_DIR = os.path.join(REPO_DIR, "debs")


def extract_control_from_deb(deb_path: str) -> str:
    with open(deb_path, "rb") as f:
        data = f.read()

    if data[:8] == b"!<arch>\n":
        pos = 8
        while pos + 60 <= len(data):
            header = data[pos : pos + 60]
            name = header[:16].decode("ascii", errors="ignore").strip().rstrip("/")
            size = int(header[48:58].decode("ascii", errors="ignore").strip() or "0")
            pos += 60
            payload = data[pos : pos + size]
            pos += size + (size % 2)
            if name.startswith("control.tar"):
                try:
                    with tarfile.open(fileobj=io.BytesIO(payload), mode="r:*") as tf:
                        for m in tf.getmembers():
                            if os.path.basename(m.name) == "control":
                                fobj = tf.extractfile(m)
                                if fobj:
                                    return fobj.read().decode("utf-8", errors="replace").strip()
                except Exception:
                    pass

    try:
        out = subprocess.check_output(["dpkg-deb", "-f", deb_path], text=True)
        return out.strip()
    except Exception as exc:
        raise RuntimeError(f"Failed to read control metadata from {deb_path}: {exc}") from exc


def hashes_for_bytes(data: bytes):
    return (
        hashlib.md5(data).hexdigest(),
        hashlib.sha1(data).hexdigest(),
        hashlib.sha256(data).hexdigest(),
    )


def build_packages_index():
    os.makedirs(DEBS_DIR, exist_ok=True)
    deb_files = sorted(
        f for f in os.listdir(DEBS_DIR) if f.endswith(".deb") and os.path.isfile(os.path.join(DEBS_DIR, f))
    )

    stanzas = []
    for fname in deb_files:
        full_path = os.path.join(DEBS_DIR, fname)
        with open(full_path, "rb") as f:
            raw = f.read()
        md5, sha1, sha256 = hashes_for_bytes(raw)
        ctrl = extract_control_from_deb(full_path)

        cleaned_lines = []
        for line in ctrl.splitlines():
            key = line.split(":", 1)[0].strip().lower()
            if key in {"filename", "size", "md5sum", "sha1", "sha256"}:
                continue
            cleaned_lines.append(line)

        cleaned_lines.extend([
            f"Filename: debs/{fname}",
            f"Size: {len(raw)}",
            f"MD5sum: {md5}",
            f"SHA1: {sha1}",
            f"SHA256: {sha256}",
        ])
        stanzas.append("\n".join(cleaned_lines))

    packages_text = ("\n\n".join(stanzas) + "\n") if stanzas else ""
    packages_bytes = packages_text.encode("utf-8")

    outputs = {
        "Packages": packages_bytes,
        "Packages.gz": gzip.compress(packages_bytes, compresslevel=9),
        "Packages.bz2": bz2.compress(packages_bytes, compresslevel=9),
        "Packages.xz": lzma.compress(packages_bytes),
    }

    for name, content in outputs.items():
        with open(os.path.join(REPO_DIR, name), "wb") as f:
            f.write(content)

    now_str = datetime.now(timezone.utc).strftime("%a, %d %b %Y %H:%M:%S +0000")
    md5_lines, sha1_lines, sha256_lines = [], [], []
    for name, content in outputs.items():
        m, s1, s256 = hashes_for_bytes(content)
        md5_lines.append(f" {m} {len(content)} {name}")
        sha1_lines.append(f" {s1} {len(content)} {name}")
        sha256_lines.append(f" {s256} {len(content)} {name}")

    release_lines = [
        "Origin: Pura3D Repository",
        "Label: Pura3D",
        "Suite: stable",
        "Version: 1.0",
        "Codename: ios",
        "Architectures: iphoneos-arm iphoneos-arm64 iphoneos-arm64e",
        "Components: main",
        "Description: Pura3D — Huawei Pura 90 3D Dynamic Photo, Depth Parallax & 3D Object Scanner for iOS 7.0 to iOS 27.2 beta 2 (Rootful, Rootless & RootHide)",
        f"Date: {now_str}",
        "MD5Sum:",
        *md5_lines,
        "SHA1:",
        *sha1_lines,
        "SHA256:",
        *sha256_lines,
        "",
    ]
    with open(os.path.join(REPO_DIR, "Release"), "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(release_lines))

    print(f"Indexed {len(deb_files)} package(s) -> Packages, Packages.gz, Packages.bz2, Packages.xz, Release")


if __name__ == "__main__":
    build_packages_index()
