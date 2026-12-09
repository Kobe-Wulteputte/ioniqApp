#!/usr/bin/env python3
"""Generate a crisp 99x99 transparent RGBA PNG icon matching Hyundai Gen5W eco3.0
OOTB Home Grid icons (teal-to-cyan gradient glyph on transparent background,
designed to sit cleanly inside Hyundai's native home_bg_icon_n tile in both Day & Night modes).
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
    """Hyundai eco3.0 signature teal (#00CFA2) -> electric cyan (#00A4EB) gradient."""
    t = max(0.0, min(1.0, (x * 0.65 + y * 0.35) / float(w)))
    r = int(0 + (0 - 0) * t)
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


def draw_rounded_stroke(buf, w, h, x0, y0, rw, rh, rad, stroke, alpha=255):
    half = stroke / 2.0
    for y in range(max(0, int(y0 - stroke - 2)), min(h, int(y0 + rh + stroke + 3))):
        for x in range(max(0, int(x0 - stroke - 2)), min(w, int(x0 + rw + stroke + 3))):
            d = abs(sd_rounded_rect(x + 0.5, y + 0.5, x0, y0, rw, rh, rad)) - half
            if d < 0.8:
                cov = max(0.0, min(1.0, 0.8 - d))
                r, g, b = hyundai_grad(x, y, w, h)
                blend(buf, w, h, x, y, r, g, b, int(alpha * cov))


def draw_rounded_fill(buf, w, h, x0, y0, rw, rh, rad, alpha=255, override_rgb=None):
    for y in range(max(0, int(y0 - 2)), min(h, int(y0 + rh + 3))):
        for x in range(max(0, int(x0 - 2)), min(w, int(x0 + rw + 3))):
            d = sd_rounded_rect(x + 0.5, y + 0.5, x0, y0, rw, rh, rad)
            if d < 0.8:
                cov = max(0.0, min(1.0, 0.8 - d))
                r, g, b = override_rgb if override_rgb else hyundai_grad(x, y, w, h)
                blend(buf, w, h, x, y, r, g, b, int(alpha * cov))


def draw_circle(buf, w, h, cx, cy, rad, alpha=255, override_rgb=None):
    for y in range(max(0, int(cy - rad - 2)), min(h, int(cy + rad + 3))):
        for x in range(max(0, int(cx - rad - 2)), min(w, int(cx + rad + 3))):
            d = math.hypot(x + 0.5 - cx, y + 0.5 - cy) - rad
            if d < 0.8:
                cov = max(0.0, min(1.0, 0.8 - d))
                r, g, b = override_rgb if override_rgb else hyundai_grad(x, y, w, h)
                blend(buf, w, h, x, y, r, g, b, int(alpha * cov))


def generate_icon(out_path):
    w = h = 99
    buf = bytearray(w * h * 4)

    # Top Wi-Fi arcs (Hyundai eco3.0 teal->cyan gradient, crisp 4.5px strokes)
    cx, cy = 49.5, 42.0
    for y in range(10, 44):
        for x in range(18, 82):
            dx = x + 0.5 - cx
            dy = y + 0.5 - cy
            if dy > -2.0:
                continue
            ang = math.atan2(-dy, dx)
            if ang < math.radians(40) or ang > math.radians(140):
                continue
            dist = math.hypot(dx, dy)
            for ring_r in (14.5, 25.0):
                d = abs(dist - ring_r) - 2.3
                if d < 0.8:
                    cov = max(0.0, min(1.0, 0.8 - d))
                    r, g, b = hyundai_grad(x, y, w, h)
                    blend(buf, w, h, x, y, r, g, b, int(255 * cov))

    # Top toggle pill: FILLED teal->cyan with clean white knob on right (Active)
    draw_rounded_fill(buf, w, h, 20, 44, 59, 19, 9.5, alpha=255)
    draw_circle(buf, w, h, 69.5, 53.5, 6.2, alpha=255, override_rgb=(255, 255, 255))

    # Bottom toggle pill: OUTLINED teal->cyan with filled knob on left (Control)
    draw_rounded_stroke(buf, w, h, 20, 69, 59, 19, 9.5, stroke=3.4, alpha=255)
    draw_circle(buf, w, h, 29.5, 78.5, 5.5, alpha=255)

    os.makedirs(os.path.dirname(os.path.abspath(out_path)), exist_ok=True)
    with open(out_path, "wb") as f:
        f.write(make_png(w, h, buf))


if __name__ == "__main__":
    out = sys.argv[1] if len(sys.argv) > 1 else "build/icon_ioniq_control.png"
    generate_icon(out)
    print("Generated", out)
