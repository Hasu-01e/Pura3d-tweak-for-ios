#!/usr/bin/env python3
"""
Generate Pura3D Huawei Pura 90 XMAGE-inspired holographic prism icons & banner
using Python standard library only (no Pillow required).
Outputs:
  - repo/CydiaIcon.png      (128x128)
  - prefs/Resources/icon.png (58x58)
  - repo/assets/banner.png  (960x340)
"""
import math
import os
import struct
import zlib

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def write_png(path, width, height, rgba_bytes):
    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    raw = bytearray()
    stride = width * 4
    for y in range(height):
        raw.append(0)
        raw.extend(rgba_bytes[y * stride : (y + 1) * stride])

    ihdr = struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0)
    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", zlib.compress(bytes(raw), 9)) + chunk(b"IEND", b"")
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as f:
        f.write(png)


def clamp(v, lo=0, hi=255):
    return max(lo, min(hi, int(round(v))))


def dist_segment(px, py, ax, ay, bx, by):
    vx, vy = bx - ax, by - ay
    wx, wy = px - ax, py - ay
    denom = vx * vx + vy * vy + 1e-9
    t = max(0.0, min(1.0, (wx * vx + wy * vy) / denom))
    return math.hypot(px - (ax + t * vx), py - (ay + t * vy))


def render_prism_icon(path, size=128):
    buf = bytearray(size * size * 4)
    radius = size * 0.225

    # Isometric 3D cube vertices in normalized [-1, 1] space
    top = (0.0, -0.52)
    mid = (0.0, 0.04)
    bot = (0.0, 0.56)
    ul = (-0.48, -0.24)
    ur = (0.48, -0.24)
    ll = (-0.48, 0.28)
    lr = (0.48, 0.28)

    edges = [
        (top, ul), (top, ur), (ul, mid), (ur, mid),
        (ul, ll), (ur, lr), (mid, bot), (ll, bot), (lr, bot),
    ]

    for y in range(size):
        for x in range(size):
            dx = max(radius - x, 0.0, x - (size - 1 - radius))
            dy = max(radius - y, 0.0, y - (size - 1 - radius))
            d_corner = math.hypot(dx, dy)
            alpha = 1.0 if d_corner <= radius else max(0.0, 1.0 - (d_corner - radius))

            u = x / float(size - 1)
            v = y / float(size - 1)
            nx = (u - 0.5) * 2.0
            ny = (v - 0.5) * 2.0

            # Deep obsidian metallic camera housing gradient + Pura gold & cyan aura
            r = 10 + 18 * (1.0 - v)
            g = 13 + 22 * (1.0 - v)
            b = 26 + 34 * u

            glow_gold = max(0.0, 1.0 - math.hypot((nx - 0.35) * 1.1, (ny + 0.38) * 1.1)) ** 2
            glow_cyan = max(0.0, 1.0 - math.hypot((nx + 0.38) * 1.1, (ny - 0.35) * 1.1)) ** 2
            r += glow_gold * 195 + glow_cyan * 25
            g += glow_gold * 135 + glow_cyan * 175
            b += glow_gold * 45  + glow_cyan * 235

            # Outer camera lens ring
            rad_c = math.hypot(nx, ny)
            ring_dist = abs(rad_c - 0.72)
            if ring_dist < 0.045:
                k = 1.0 - ring_dist / 0.045
                r += k * 140
                g += k * 125
                b += k * 85

            # Glowing 3D isometric cube wireframe + inner lens aperture dot
            min_e = min(dist_segment(nx, ny, a[0], a[1], bpt[0], bpt[1]) for a, bpt in edges)
            if min_e < 0.068:
                k = max(0.0, 1.0 - min_e / 0.068)
                # Blend gold on right edges, cyan on left edges, crisp white core
                r = r * (1.0 - k) + (255 if min_e < 0.028 else (255 if nx >= 0 else 80)) * k
                g = g * (1.0 - k) + (255 if min_e < 0.028 else (212 if nx >= 0 else 230)) * k
                b = b * (1.0 - k) + (255 if min_e < 0.028 else (102 if nx >= 0 else 255)) * k

            # Central holographic aperture core
            core_d = math.hypot(nx - mid[0], ny - mid[1])
            if core_d < 0.14:
                c_k = (1.0 - core_d / 0.14) ** 1.4
                r += c_k * 220
                g += c_k * 200
                b += c_k * 165

            idx = (y * size + x) * 4
            buf[idx] = clamp(r)
            buf[idx + 1] = clamp(g)
            buf[idx + 2] = clamp(b)
            buf[idx + 3] = clamp(alpha * 255)
    write_png(path, size, size, buf)


def render_banner(path, width=960, height=340):
    buf = bytearray(width * height * 4)
    top = (0.0, -0.58)
    mid = (0.0, 0.04)
    bot = (0.0, 0.62)
    ul = (-0.54, -0.26)
    ur = (0.54, -0.26)
    ll = (-0.54, 0.30)
    lr = (0.54, 0.30)
    edges = [
        (top, ul), (top, ur), (ul, mid), (ur, mid),
        (ul, ll), (ur, lr), (mid, bot), (ll, bot), (lr, bot),
    ]

    for y in range(height):
        v = y / float(height - 1)
        for x in range(width):
            u = x / float(width - 1)

            # Deep obsidian XMAGE canvas with holographic depth contour rings & gold/cyan nebulae
            r = 7 + 12 * v
            g = 10 + 14 * (1.0 - v)
            b = 20 + 24 * u

            orb1 = max(0.0, 1.0 - math.hypot((u - 0.24) * 2.1, (v - 0.45) * 1.4)) ** 2
            orb2 = max(0.0, 1.0 - math.hypot((u - 0.76) * 2.1, (v - 0.50) * 1.4)) ** 2
            orb3 = max(0.0, 1.0 - math.hypot((u - 0.50) * 2.8, (v - 0.48) * 1.6)) ** 2

            r += orb1 * 22  + orb2 * 220 + orb3 * 90
            g += orb1 * 175 + orb2 * 145 + orb3 * 165
            b += orb1 * 245 + orb2 * 52  + orb3 * 220

            # Subtle perspective depth grid lines across lower horizon
            if v > 0.58:
                gv = (v - 0.58) / 0.42
                line_h = abs((gv * 7.0) % 1.0 - 0.5)
                line_v = abs((((u - 0.5) / (gv + 0.22)) * 4.0) % 1.0 - 0.5)
                if line_h > 0.465 or line_v > 0.475:
                    fade = gv * 0.28
                    r += 70 * fade
                    g += 205 * fade
                    b += 255 * fade

            # Center holographic 3D prism emblem
            cx = (x - width * 0.5) / 118.0
            cy = (y - height * 0.48) / 118.0
            rad_c = math.hypot(cx, cy)
            if abs(rad_c - 0.86) < 0.035:
                k = 1.0 - abs(rad_c - 0.86) / 0.035
                r += k * 190
                g += k * 165
                b += k * 95

            min_e = min(dist_segment(cx, cy, a[0], a[1], bpt[0], bpt[1]) for a, bpt in edges)
            if min_e < 0.062:
                k = max(0.0, 1.0 - min_e / 0.062)
                r = r * (1.0 - k) + (255 if min_e < 0.025 else (255 if cx >= 0 else 95)) * k
                g = g * (1.0 - k) + (255 if min_e < 0.025 else (212 if cx >= 0 else 235)) * k
                b = b * (1.0 - k) + (255 if min_e < 0.025 else (112 if cx >= 0 else 255)) * k

            idx = (y * width + x) * 4
            buf[idx] = clamp(r)
            buf[idx + 1] = clamp(g)
            buf[idx + 2] = clamp(b)
            buf[idx + 3] = 255
    write_png(path, width, height, buf)


if __name__ == "__main__":
    cydia_icon = os.path.join(ROOT, "repo", "CydiaIcon.png")
    prefs_icon = os.path.join(ROOT, "prefs", "Resources", "icon.png")
    banner = os.path.join(ROOT, "repo", "assets", "banner.png")
    render_prism_icon(cydia_icon, 128)
    render_prism_icon(prefs_icon, 58)
    render_banner(banner, 960, 340)
    print(f"Generated:\n  - {cydia_icon}\n  - {prefs_icon}\n  - {banner}")
