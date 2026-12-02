"""Deterministic, parameterized CAD-like PDF stress corpus; not actual CAD drawings.

Requires PyMuPDF. Examples (start with a small smoke sample):
  python tests/gen_complex_pdf.py testdata/stress-smoke.pdf --pages 2 --paths 100
  python tests/gen_complex_pdf.py testdata/stress-200.pdf --pages 200 --paths 1000
  python tests/gen_complex_pdf.py testdata/stress-500.pdf --pages 500 --paths 10000 --font-file C:/path/to/cjk.ttf
Use local output paths. Do not commit generated huge PDFs or private drawings.
Each path is painted separately; --paths is the requested number per page, not
the number of line segments. The manifest records actual sample path counts.
"""
import argparse
import hashlib
import json
import math
from pathlib import Path
import random
import struct
import time
import zlib

import pymupdf as fitz


def png_chunk(kind, data):
    return (struct.pack(">I", len(data)) + kind + data
            + struct.pack(">I", zlib.crc32(kind + data) & 0xffffffff))


def raster_tile(seed, size=192):
    rng = random.Random(seed)
    rows = []
    for y in range(size):
        row = bytearray([0])
        for x in range(size):
            v = int(104 + 35 * math.sin(x / 11) + 40 * math.cos(y / 19) + rng.randrange(30))
            row.extend((v, min(255, v + 20), max(0, v - 18)))
        rows.append(row)
    return (b"\x89PNG\r\n\x1a\n"
            + png_chunk(b"IHDR", struct.pack(">IIBBBBB", size, size, 8, 2, 0, 0, 0))
            + png_chunk(b"IDAT", zlib.compress(b"".join(rows), 6))
            + png_chunk(b"IEND", b""))


def draw_paths(page, n, rng):
    w, h = page.rect.width, page.rect.height
    colors = [(0.1, 0.1, 0.1), (0.12, 0.28, 0.65),
              (0.55, 0.15, 0.15), (0.12, 0.42, 0.20)]
    # A CAD-like base network: separate paths with mixed curves, fills, dashes,
    # multiple segments, line widths and colors, not repeated blank pages.
    for start in range(0, n, 250):
        shape = page.new_shape()
        for i in range(start, min(n, start + 250)):
            x, y = rng.uniform(30, w - 90), rng.uniform(40, h - 90)
            dx, dy = rng.uniform(5, 55), rng.uniform(3, 40)
            typ = i % 7
            fill = None
            close = False
            if typ == 0:
                shape.draw_bezier((x, y), (x + dx, y - dy / 2),
                                  (x + dx / 2, y + dy), (x + dx, y + dy))
            elif typ == 1:
                shape.draw_rect(fitz.Rect(x, y, x + dx, y + dy))
                fill = (0.86, 0.88, 0.83)
                close = True
            elif typ == 2:
                shape.draw_circle((x, y), min(dx, dy) / 3)
                close = True
            else:
                shape.draw_polyline([(x, y), (x + dx / 3, y + dy / 2),
                                     (x + dx / 2, y - dy / 3), (x + dx, y + dy)])
            shape.finish(width=(0.15, 0.3, 0.5, 0.8)[i % 4],
                         color=colors[i % len(colors)], fill=fill,
                         dashes="[3 2] 0" if typ == 3 else None, closePath=close)
        shape.commit()


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("output", type=Path)
    ap.add_argument("--pages", type=int, default=200)
    ap.add_argument("--paths", type=int, default=1000)
    ap.add_argument("--seed", type=int, default=20261202)
    ap.add_argument("--font-file", type=Path, help="Optional licensed local CJK TTF/OTF; never uploaded")
    ap.add_argument("--image-every", type=int, default=10,
                    help="Add a mixed raster reference on every Nth page; 0 disables")
    ap.add_argument("--overwrite", action="store_true")
    args = ap.parse_args()
    if args.pages < 1 or args.paths < 1 or args.image_every < 0:
        ap.error("pages and paths must be positive; image-every must be nonnegative")
    if args.output.exists() and not args.overwrite:
        ap.error("output exists; use a new name or --overwrite")
    if args.font_file and not args.font_file.is_file():
        ap.error("font-file not found")
    args.output.parent.mkdir(parents=True, exist_ok=True)
    start = time.perf_counter()
    doc = fitz.open()
    toc = []
    try:
        for i in range(args.pages):
            # A3 landscape for most drawings, A3 portrait for occasional schedules.
            w, h = (842, 1191) if i % 9 == 8 else (1191, 842)
            page = doc.new_page(width=w, height=h)
            rng = random.Random(args.seed + i)
            if args.image_every and i % args.image_every == 0:
                page.insert_image(fitz.Rect(w - 285, 40, w - 35, 290),
                                  stream=raster_tile(args.seed + i))
            draw_paths(page, args.paths, rng)
            page.draw_rect(fitz.Rect(15, 15, w - 15, h - 15), width=0.7)
            page.draw_rect(fitz.Rect(w - 345, h - 95, w - 15, h - 15), width=0.5,
                           fill=(1, 1, 1))
            fontname = "helv"
            if args.font_file:
                page.insert_font(fontname="stressCJK", fontfile=str(args.font_file))
                fontname = "stressCJK"
            for j in range(60):
                x, y = rng.uniform(30, w - 110), rng.uniform(40, h - 100)
                label = f"K{j // 10}+{(i * 17 + j * 31) % 1000:03d}"
                if args.font_file:
                    label += " 给水"
                page.insert_text((x, y), label, fontname=fontname, fontsize=6,
                                 color=(0.12, 0.18, 0.28))
            page.insert_text((w - 330, h - 70), f"CAD-LIKE STRESS / SHEET {i + 1:04d}",
                             fontname=fontname, fontsize=12)
            page.insert_text((w - 330, h - 42), f"A3 / seed {args.seed} / paths {args.paths}",
                             fontname=fontname, fontsize=9)
            if i % 10 == 0:
                toc.append([1, f"Drawing group {i // 10 + 1}", i + 1])
            if (i + 1) % 25 == 0:
                print(f"generated {i + 1}/{args.pages}", flush=True)
        doc.set_toc(toc)
        doc.save(str(args.output), garbage=3, deflate=True)
    finally:
        doc.close()

    samples = []
    with fitz.open(str(args.output)) as check:
        assert check.page_count == args.pages
        for idx in sorted({0, args.pages // 2, args.pages - 1}):
            page = check[idx]
            drawings = page.get_drawings()
            samples.append({"page": idx + 1, "paths": len(drawings),
                            "drawing_items": sum(len(d["items"]) for d in drawings),
                            "images": len(page.get_images()),
                            "text_chars": len(page.get_text())})
            assert len(drawings) >= args.paths
    manifest = {"file": args.output.name, "pages": args.pages,
                "requested_paths_per_page": args.paths, "seed": args.seed,
                "optional_cjk_font": bool(args.font_file), "image_every": args.image_every,
                "bytes": args.output.stat().st_size,
                "sha256": hashlib.file_digest(args.output.open("rb"), "sha256").hexdigest(),
                "generation_seconds": round(time.perf_counter() - start, 3),
                "pymupdf": fitz.VersionBind, "samples": samples,
                "limitation": "Synthetic CAD-like corpus, not a real CAD export; no claim of layer/clip/form coverage."}
    out = args.output.with_suffix(".manifest.json")
    out.write_text(json.dumps(manifest, indent=2), encoding="utf-8")
    print(json.dumps(manifest, indent=2))


if __name__ == "__main__":
    main()
