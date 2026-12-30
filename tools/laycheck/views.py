"""Draw top and side views of fitted skin. Pass .bin files from LAY_VIEWS."""
import math
import struct
import sys
import zlib
from pathlib import Path

files = sys.argv[1:]
w, h = 440, 380
width, height = w * 4, h * math.ceil(len(files) / 4)
rgb = bytearray(bytes([245, 244, 240]) * width * height)
palette = [bytes.fromhex(hexcode) for hexcode in (
    '304965', 'cf9239', 'b87928', 'c56856', 'c08a32',
    'd89b42', 'd18167', '446088', '4c6994', '202638')]


def draw(n, file):
    x0, y0 = n % 4 * w, n // 4 * h

    def point(x, y, r, color):
        for j in range(max(0, y-r), min(h, y+r+1)):
            for i in range(max(0, x-r), min(w, x+r+1)):
                a = ((y0+j)*width + x0+i) * 3
                rgb[a:a+3] = color

    pts = list(struct.iter_unpack('ffff', Path(file).read_bytes()))
    xs, ys, zs, _ = zip(*(p for p in pts if p[3] >= 0))
    scale = min((w-16) / (max(zs)-min(zs)), (h-42) / (max(xs)-min(xs) + max(ys)-min(ys)))
    center = (min(zs) + max(zs)) / 2
    left, bottom = min(xs), min(ys)
    for side in [False, True]:
        for x, y, z, k in sorted(pts, key=lambda p: p[0 if side else 1]):
            if k < 0 and not side:
                continue
            c = palette[int(k)] if k >= 0 else b'\x83\x89\x88'
            row = h-16-(y-bottom)*scale if side else 8+(x-left)*scale
            point(round(w/2 - (z-center)*scale), round(row), int(k >= 0), c)
    for i in range(w):
        point(i, 0, 0, b'\xff\xff\xff')
    print(n+1, file)


def chunk(tag, data):
    return struct.pack('>I', len(data)) + tag + data + struct.pack('>I', zlib.crc32(tag+data))


for n, file in enumerate(files):
    draw(n, file)
rows = b''.join(b'\0'+rgb[i:i+width*3] for i in range(0, len(rgb), width*3))
header = struct.pack('>IIBBBBB', width, height, 8, 2, 0, 0, 0)
Path('.out/lay/views.png').write_bytes(b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', header)
                                        + chunk(b'IDAT', zlib.compress(rows)) + chunk(b'IEND', b''))
