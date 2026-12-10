#!/usr/bin/env python3
"""Generate AppIcon.icns (blue rounded square with a white L) without any image library."""
import zlib, struct, os, subprocess, sys, tempfile
def png(size, path):
    rows = []; r = size // 5
    for y in range(size):
        row = bytearray()
        for x in range(size):
            inside = True
            for cx, cy in ((r, r), (size-1-r, r), (r, size-1-r), (size-1-r, size-1-r)):
                if ((x < r and cx == r) or (x > size-1-r and cx != r)) and ((y < r and cy == r) or (y > size-1-r and cy != r)):
                    if (x-cx)**2 + (y-cy)**2 > r*r: inside = False
            if not inside: row += b"\x00\x00\x00\x00"; continue
            w = size*0.16; lx0, lx1 = size*0.32, size*0.32 + w; ly0, ly1 = size*0.22, size*0.78; bx1 = size*0.70
            in_l = (lx0 <= x < lx1 and ly0 <= y < ly1) or (lx0 <= x < bx1 and ly1 - w <= y < ly1)
            row += b"\xff\xff\xff\xff" if in_l else b"\x2b\x6c\xe0\xff"
        rows.append(b"\x00" + bytes(row))
    raw = b"".join(rows)
    def chunk(t, d): return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xffffffff)
    open(path, "wb").write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b""))
out = sys.argv[1] if len(sys.argv) > 1 else "AppIcon.icns"
with tempfile.TemporaryDirectory() as td:
    iconset = os.path.join(td, "AppIcon.iconset"); os.makedirs(iconset)
    for s in (16, 32, 128, 256, 512):
        png(s, f"{iconset}/icon_{s}x{s}.png"); png(s*2, f"{iconset}/icon_{s}x{s}@2x.png")
    subprocess.run(["iconutil", "-c", "icns", iconset, "-o", out], check=True)
print("wrote", out)
