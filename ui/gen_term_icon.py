#!/usr/bin/env python3
"""Generate a crisp 99x99 transparent RGBA PNG icon for the Terminal Home Grid tile,
matching Hyundai Gen5W eco3.0 OOTB icons (teal->cyan gradient glyph on transparent background).
Zero external dependencies (stdlib zlib + struct only).
"""
import math
import os
import struct
import sys
import zlib


def make_png(width, height, rgba_bytes):
    def chunk(tag, data):
        return (
            struct.pack("!I", len(data))
            + tag
            + data
            + struct.pack("!I", zlib.crc32(tag + data) & 0xFFFFFFFF)
        )

    raw = bytearray()
    stride = width * 4
    for y in range(height):
        raw.append(0)
        raw.extend(rgba_bytes[y * stride : (y + 1) * stride])

    ihdr = struct.pack("!IIBBBBB", width, height, 8, 6, 0, 0, 0)
    return (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", ihdr)
        + chunk(b"IDAT", zlib.compress(bytes(raw), 9))
        + chunk(b"IEND", b"")
    )


def hyundai_grad(x, y, w=99, h=99):
    t = max(0.0, min(1.0, (x * 0.65 + y * 0.35) / float(w)))
    r = 0
    g = int(207 + (164 - 207) * t)
    b = int(162 + (235 - 162) * t)
    return r, g, b


def blend(buf, w, h, x, y, r, g, b, a):
    if x < 0 or y < 0 or x >= w or y >= h or a <= 0:
        return
    idx = (y * w + x) * 4
    da = buf[idx + 3] / 255.0
    sa = a / 255.0
    oa = sa + da * (1.0 - sa)
    if oa <= 0:
        return
    buf[idx] = int((r * sa + buf[idx] * da * (1.0 - sa)) / oa)
    buf[idx + 1] = int((g * sa + buf[idx + 1] * da * (1.0 - sa)) / oa)
    buf[idx + 2] = int((b * sa + buf[idx + 2] * da * (1.0 - sa)) / oa)
    buf[idx + 3] = int(oa * 255)


def sd_rounded_rect(px, py, x0, y0, rw, rh, rad):
    cx = min(max(px, x0 + rad), x0 + rw - rad)
    cy = min(max(py, y0 + rad), y0 + rh - rad)
    return math.hypot(px - cx, py - cy) - rad


def sd_segment(px, py, ax, ay, bx, by):
    vx, vy = bx - ax, by - ay
    wx, wy = px - ax, py - ay
    c1 = vx * wx + vy * wy
    if c1 <= 0:
        return math.hypot(px - ax, py - ay)
    c2 = vx * vx + vy * vy
    if c2 <= c1:
        return math.hypot(px - bx, py - by)
    t = c1 / c2
    return math.hypot(px - (ax + t * vx), py - (ay + t * vy))


def draw_rounded_stroke(buf, w, h, x0, y0, rw, rh, rad, stroke):
    half = stroke / 2.0
    for y in range(max(0, int(y0 - stroke - 2)), min(h, int(y0 + rh + stroke + 3))):
        for x in range(max(0, int(x0 - stroke - 2)), min(w, int(x0 + rw + stroke + 3))):
            d = abs(sd_rounded_rect(x + 0.5, y + 0.5, x0, y0, rw, rh, rad)) - half
            if d < 0.8:
                cov = max(0.0, min(1.0, 0.8 - d))
                r, g, b = hyundai_grad(x, y, w, h)
                blend(buf, w, h, x, y, r, g, b, int(255 * cov))


def draw_line(buf, w, h, ax, ay, bx, by, stroke):
    half = stroke / 2.0
    x0 = max(0, int(min(ax, bx) - stroke - 2))
    x1 = min(w, int(max(ax, bx) + stroke + 3))
    y0 = max(0, int(min(ay, by) - stroke - 2))
    y1 = min(h, int(max(ay, by) + stroke + 3))
    for y in range(y0, y1):
        for x in range(x0, x1):
            d = sd_segment(x + 0.5, y + 0.5, ax, ay, bx, by) - half
            if d < 0.8:
                cov = max(0.0, min(1.0, 0.8 - d))
                r, g, b = hyundai_grad(x, y, w, h)
                blend(buf, w, h, x, y, r, g, b, int(255 * cov))


def generate_icon(out_path):
    w = h = 99
    buf = bytearray(w * h * 4)

    # Outer terminal frame (clean rounded stroke matching Hyundai OEM icon line weight)
    draw_rounded_stroke(buf, w, h, 14, 18, 71, 63, 12, stroke=4.6)

    # Subtle top window bar line
    draw_line(buf, w, h, 16, 33, 83, 33, stroke=3.2)

    # Prompt chevron '>'
    draw_line(buf, w, h, 28, 46, 44, 56, stroke=5.0)
    draw_line(buf, w, h, 44, 56, 28, 66, stroke=5.0)

    # Prompt underscore '_'
    draw_line(buf, w, h, 52, 66, 70, 66, stroke=5.0)

    os.makedirs(os.path.dirname(os.path.abspath(out_path)), exist_ok=True)
    with open(out_path, "wb") as f:
        f.write(make_png(w, h, buf))


if __name__ == "__main__":
    out = sys.argv[1] if len(sys.argv) > 1 else "build/icon_ioniq_terminal.png"
    generate_icon(out)
    print("Generated", out)
