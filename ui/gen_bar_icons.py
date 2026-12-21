#!/usr/bin/env python3
"""Pure-Python (zero external deps) generator for Hyundai Gen5W_L eco3.0 status bar icons.
Tinted live in QML via ColorOverlay to match Day/Night status bar text colors:
  - bar_precond.png (46x30): 3px rounded battery outline + terminals + 3 heat waves
  - bar_carplay.png (32x32): clean rounded CarPlay play-in-screen + dock glyph
"""
import math
import os
import struct
import sys
import zlib


def write_png_rgba(path, w, h, alpha_grid):
    raw = bytearray()
    for y in range(h):
        raw.append(0)
        row = alpha_grid[y]
        for x in range(w):
            a = max(0, min(255, int(round(row[x] * 255.0))))
            raw.extend((255, 255, 255, a))

    def chunk(tag, data):
        return (
            struct.pack(">I", len(data))
            + tag
            + data
            + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)
        )

    ihdr = struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0)
    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", zlib.compress(bytes(raw), 9)) + chunk(b"IEND", b"")
    os.makedirs(os.path.dirname(os.path.abspath(path)), exist_ok=True)
    with open(path, "wb") as f:
        f.write(png)
    print("Generated", path)


def sd_round_rect(px, py, x0, y0, x1, y1, r):
    cx = 0.5 * (x0 + x1)
    cy = 0.5 * (y0 + y1)
    bx = 0.5 * (x1 - x0) - r
    by = 0.5 * (y1 - y0) - r
    qx = abs(px - cx) - bx
    qy = abs(py - cy) - by
    return math.hypot(max(qx, 0.0), max(qy, 0.0)) + min(max(qx, qy), 0.0) - r


def sd_segment(px, py, ax, ay, bx, by):
    pax, pay = px - ax, py - ay
    bax, bay = bx - ax, by - ay
    h = max(0.0, min(1.0, (pax * bax + pay * bay) / max(1e-9, bax * bax + bay * bay)))
    return math.hypot(pax - bax * h, pay - bay * h)


def sd_triangle(px, py, ax, ay, bx, by, cx, cy):
    def edge(x1, y1, x2, y2):
        return (px - x1) * (y2 - y1) - (py - y1) * (x2 - x1)
    d1 = edge(ax, ay, bx, by)
    d2 = edge(bx, by, cx, cy)
    d3 = edge(cx, cy, ax, ay)
    inside = (d1 >= 0 and d2 >= 0 and d3 >= 0) or (d1 <= 0 and d2 <= 0 and d3 <= 0)
    dist = min(
        sd_segment(px, py, ax, ay, bx, by),
        sd_segment(px, py, bx, by, cx, cy),
        sd_segment(px, py, cx, cy, ax, ay),
    )
    return -dist if inside else dist


def supersample(w, h, fn, ss=4):
    grid = [[0.0] * w for _ in range(h)]
    inv = 1.0 / (ss * ss)
    for y in range(h):
        for x in range(w):
            acc = 0.0
            for sy in range(ss):
                py = y + (sy + 0.5) / ss
                for sx in range(ss):
                    px = x + (sx + 0.5) / ss
                    if fn(px, py):
                        acc += 1.0
            grid[y][x] = acc * inv
    return grid


def gen_precond(out_path):
    w, h = 46, 30
    # Precompute 3 heat-wave polylines
    waves = []
    for cx in (13.5, 23.0, 32.5):
        pts = [(cx + 1.8 * math.sin(i / 20.0 * 2.0 * math.pi), 12.0 + i / 20.0 * 11.0) for i in range(21)]
        waves.append(pts)

    def hit(px, py):
        # Battery body outline (3px thick)
        d_body = sd_round_rect(px, py, 1.5, 6.5, 44.5, 28.5, 4.0)
        if abs(d_body) <= 1.5:
            return True
        # Two top battery terminals
        if sd_round_rect(px, py, 8.0, 2.0, 16.0, 6.8, 1.5) <= 0.0:
            return True
        if sd_round_rect(px, py, 30.0, 2.0, 38.0, 6.8, 1.5) <= 0.0:
            return True
        # Three heat waves
        for pts in waves:
            for i in range(len(pts) - 1):
                if sd_segment(px, py, pts[i][0], pts[i][1], pts[i + 1][0], pts[i + 1][1]) <= 1.3:
                    return True
        return False

    write_png_rgba(out_path, w, h, supersample(w, h, hit, ss=4))


def gen_carplay(out_path):
    w, h = 32, 32

    def hit(px, py):
        # Rounded screen frame (2.6px stroke)
        d_box = sd_round_rect(px, py, 2.2, 2.2, 29.8, 29.8, 7.2)
        if abs(d_box) <= 1.3:
            return True
        # Left CarPlay dock dots
        for cy in (10.5, 16.0, 21.5):
            if math.hypot(px - 7.8, py - cy) <= 1.65:
                return True
        # Play triangle
        if sd_triangle(px, py, 13.8, 9.5, 13.8, 22.5, 24.8, 16.0) <= 0.0:
            return True
        return False

    write_png_rgba(out_path, w, h, supersample(w, h, hit, ss=4))


def main():
    if len(sys.argv) != 3:
        print(f"Usage: {sys.argv[0]} <bar_precond.png> <bar_carplay.png>", file=sys.stderr)
        sys.exit(2)
    gen_precond(sys.argv[1])
    gen_carplay(sys.argv[2])


if __name__ == "__main__":
    main()
