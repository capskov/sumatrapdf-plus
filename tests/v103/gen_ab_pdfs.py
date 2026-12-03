"""Generate two same-shape PDFs with distinguishable page text (A old / B new)
plus a third independent PDF, for V1.0.3 external-save-conflict tests.

usage: python tests/v103/gen_ab_pdfs.py <outdir>
Not committed to git: outputs go to a temporary test directory.
"""
import os
import sys

import pymupdf


def make(path: str, prefix: str, accent: tuple) -> None:
    doc = pymupdf.open()
    for i in range(3):
        page = doc.new_page(width=595, height=842)
        page.insert_text((72, 120), f"{prefix}-P{i + 1}", fontsize=26, color=(0, 0, 0))
        page.draw_rect(pymupdf.Rect(60, 150, 535, 300), color=accent, width=1.2)
        page.insert_text((72, 340), f"page {i + 1} of 3 ({prefix})", fontsize=12)
    doc.save(path, garbage=3, deflate=True)
    doc.close()


def main() -> int:
    outdir = sys.argv[1]
    os.makedirs(outdir, exist_ok=True)
    make(os.path.join(outdir, "A.pdf"), "OLD-A", (0.8, 0.1, 0.1))
    make(os.path.join(outdir, "B.pdf"), "NEW-B", (0.1, 0.3, 0.8))
    make(os.path.join(outdir, "third.pdf"), "THIRD-C", (0.1, 0.6, 0.2))
    print("generated A/B/third in", outdir)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
