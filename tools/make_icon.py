#!/usr/bin/env python3
"""Generate the Glassy logo: resources/glassy.png, resources/glassy.ico, resources/glassy.icns.

Needs Pillow (pip install pillow). Run from the repo root:  python tools/make_icon.py
"""
import math
import os
import struct
import sys

from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RES = os.path.join(ROOT, "resources")
S = 1024  # master size


def clamp(v, lo=0.0, hi=1.0):
    return lo if v < lo else hi if v > hi else v


def smooth(a, b, x):
    t = clamp((x - a) / (b - a))
    return t * t * (3 - 2 * t)


def render(size=S):
    """Rounded gradient tile + glass lens + white magnifier handle."""
    img = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    px = img.load()
    k = size / 1024.0

    # geometry (in 1024 space)
    rad = 224.0                 # tile corner radius
    cx, cy = 432.0, 432.0       # lens centre
    lr = 232.0                  # lens outer radius (white rim outer edge)
    rim = 34.0                  # white rim thickness
    hr = 40.0                   # handle half width
    hx0, hy0 = 0.70710678, 0.70710678
    t0 = lr - 10.0              # handle start, measured from centre along diagonal
    t1 = 560.0                  # handle end

    dxc, dyc = 512.0, 512.0

    for y in range(size):
        py = (y + 0.5) / k
        for x in range(size):
            px_ = (x + 0.5) / k

            # --- rounded tile SDF ---
            qx = abs(px_ - dxc) - (512.0 - rad)
            qy = abs(py - dyc) - (512.0 - rad)
            outside = math.hypot(max(qx, 0.0), max(qy, 0.0))
            inside = min(max(qx, qy), 0.0)
            tsdf = outside + inside - rad
            tile = smooth(1.5, -1.5, tsdf)  # 1 inside, 0 outside
            if tile <= 0.0:
                continue

            # tile gradient: top-left dark navy -> bottom-right blue
            g = clamp(((px_ - dxc) + (py - dyc)) / 1024.0 + 0.5)
            tr = 27 + (47 - 27) * g
            tg = 42 + (111 - 42) * g
            tb = 74 + (224 - 74) * g
            # soft top sheen
            sheen = clamp(1.0 - py / 620.0) * 0.10
            tr += (255 - tr) * sheen
            tg += (255 - tg) * sheen
            tb += (255 - tb) * sheen
            # subtle inner border highlight
            edge = abs(tsdf + 6.0)  # near the tile edge
            border = (1.0 - smooth(0.0, 7.0, edge)) * 0.22
            tr += (140 - tr) * border
            tg += (190 - tg) * border
            tb += (255 - tb) * border

            R, G, B = tr, tg, tb
            A = tile

            # --- lens disc ---
            dx, dy = px_ - cx, py - cy
            d = math.hypot(dx, dy)
            disc = smooth(1.5, -1.5, d - lr)          # 1 inside outer lens circle
            ring = smooth(1.5, -1.5, d - (lr - rim))  # 1 inside glass area

            if disc > 0.0:
                # drop shadow under the lens (only outside the disc and not on the handle)
                pass
            if ring > 0.0:
                # glass: bright top-left -> blue bottom-right, with a glint
                gg = clamp((dx + dy) / (2.0 * lr) + 0.5)
                gr = 190 + (40 - 190) * gg
                gv = 225 + (130 - 225) * gg
                gb = 255 + (235 - 255) * gg
                # glint: small soft highlight near top-left inside the glass
                gx, gy = cx - lr * 0.38, cy - lr * 0.42
                gd = math.hypot(px_ - gx, py - gy)
                glint = (1.0 - smooth(0.0, lr * 0.36, gd)) * 0.55
                gr += (255 - gr) * glint
                gv += (255 - gv) * glint
                gb += (255 - gb) * glint
                R = R * (1 - ring) + gr * ring
                G = G * (1 - ring) + gv * ring
                B = B * (1 - ring) + gb * ring
            if disc > 0.0:
                # white rim over the outer ring band
                band = disc * clamp(1.0 - ring)
                R = R * (1 - band) + 255 * band
                G = G * (1 - band) + 255 * band
                B = B * (1 - band) + 255 * band

            # --- handle (rounded capsule from lens edge to bottom-right) ---
            hx, hy = px_ - cx, py - cy
            t = clamp(hx * hx0 + hy * hy0, t0, t1)
            ex, ey = hx - t * hx0, hy - t * hy0
            hd = math.hypot(ex, ey)
            cap = smooth(1.5, -1.5, hd - hr)
            if cap > 0.0:
                R = R * (1 - cap) + 255 * cap
                G = G * (1 - cap) + 255 * cap
                B = B * (1 - cap) + 255 * cap

            px[x, y] = (
                int(round(clamp(R, 0, 255))),
                int(round(clamp(G, 0, 255))),
                int(round(clamp(B, 0, 255))),
                int(round(clamp(A) * 255)),
            )
    return img


def main():
    os.makedirs(RES, exist_ok=True)
    master = render(512)  # 512 master, downscaled for all sizes (fast enough in pure Python)

    master.save(os.path.join(RES, "glassy.png"), optimize=True)
    master.resize((256, 256), Image.LANCZOS).save(os.path.join(RES, "glassy-256.png"), optimize=True)

    # --- Windows .ico (16..256, PNG-compressed entries) ---
    ico_sizes = [16, 20, 24, 32, 40, 48, 64, 128, 256]
    frames = [master.resize((s, s), Image.LANCZOS) for s in ico_sizes]
    frames[-1].save(
        os.path.join(RES, "glassy.ico"),
        format="ICO",
        sizes=[(s, s) for s in ico_sizes],
        append_images=frames[:-1],
    )

    # --- macOS .icns (PNG chunks) ---
    icns_chunks = [
        (b"icp4", 16), (b"icp5", 32), (b"icp6", 64),
        (b"ic07", 128), (b"ic08", 256), (b"ic09", 512), (b"ic10", 1024),
        (b"ic11", 32), (b"ic12", 64), (b"ic13", 256), (b"ic14", 512),
    ]
    import io
    body = b""
    for typ, s in icns_chunks:
        buf = io.BytesIO()
        master.resize((s, s), Image.LANCZOS).save(buf, format="PNG", optimize=True)
        data = buf.getvalue()
        body += typ + struct.pack(">I", len(data) + 8) + data
    with open(os.path.join(RES, "glassy.icns"), "wb") as f:
        f.write(b"icns" + struct.pack(">I", len(body) + 8) + body)

    print("Wrote resources/glassy.png, glassy-256.png, glassy.ico, glassy.icns")


if __name__ == "__main__":
    sys.exit(main())
