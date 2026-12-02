"""Generate synthetic PDFs for the page-editing and performance tests.

Includes vector line work, searchable text, bookmarks, internal links and
portrait/landscape pages of different sizes.
"""
import os
import random
from reportlab.pdfgen import canvas
from reportlab.lib.pagesizes import A4, A3

OUT = os.path.join(os.path.dirname(__file__), "..", "testdata", "cap-engineering")
os.makedirs(OUT, exist_ok=True)


def draw_sheet(c, w, h, page_no, label, seed):
    rnd = random.Random(seed)
    c.setStrokeColorRGB(0.35, 0.45, 0.6)
    c.setLineWidth(1)
    c.rect(20, 20, w - 40, h - 40)
    c.line(20, h - 70, w - 20, h - 70)
    # vector contour lines
    c.setStrokeColorRGB(0.2, 0.45, 0.75)
    for i in range(7):
        pts = []
        for k in range(14):
            x = 40 + k * (w - 80) / 13
            y = 90 + i * 40 + rnd.randint(-18, 18)
            pts.append((x, y))
        for k in range(len(pts) - 1):
            c.line(pts[k][0], pts[k][1], pts[k + 1][0], pts[k + 1][1])
    c.setFillColorRGB(0.15, 0.2, 0.25)
    c.setFont("Helvetica", 16)
    c.drawString(40, h - 50, f"{label} - sheet {page_no}")
    c.setFont("Helvetica", 10)
    c.drawString(40, 60, f"PAGE {page_no} searchable text sample engineering drawing 1:1000")
    c.drawRightString(w - 40, 40, "A3" if w > 800 else "A4")


def make_doc(path, pages):
    c = canvas.Canvas(path, pagesize=A4)
    for idx, spec in enumerate(pages, start=1):
        w, h = spec["size"]
        c.setPageSize((w, h))
        key = f"page{idx}"
        c.bookmarkPage(key)
        c.addOutlineEntry(f"Sheet {idx}", key, level=0)
        draw_sheet(c, w, h, idx, spec["label"], spec["seed"])
        if idx > 1:
            c.linkRect("", f"page{idx - 1}", (30, 30, 120, 55), relative=0)
        c.showPage()
    c.save()


base_pages = [
    {"size": A4, "label": "Water supply plan", "seed": 1},
    {"size": A4, "label": "Water supply plan", "seed": 2},
    {"size": A4, "label": "Water supply plan", "seed": 3},
    {"size": A4, "label": "Water supply plan", "seed": 4},
    {"size": A3, "label": "Landscape road section", "seed": 5},
    {"size": A3, "label": "Landscape road section", "seed": 6},
]
make_doc(os.path.join(OUT, "pageedit-base.pdf"), base_pages)

source_pages = [
    {"size": A4, "label": "Design change A", "seed": 11},
    {"size": A4, "label": "Design change B", "seed": 12},
    {"size": A4, "label": "Design change C", "seed": 13},
]
make_doc(os.path.join(OUT, "pageedit-source.pdf"), source_pages)

mismatch_pages = [
    {"size": A3, "label": "Wrong size", "seed": 21},
    {"size": A3, "label": "Wrong size", "seed": 22},
    {"size": A3, "label": "Wrong size", "seed": 23},
]
make_doc(os.path.join(OUT, "pageedit-mismatch.pdf"), mismatch_pages)

# Big CAD-like document for performance measurements.
big_path = os.path.join(OUT, "perf-300p.pdf")
c = canvas.Canvas(big_path, pagesize=A3)
for idx in range(1, 301):
    w, h = A3
    c.setPageSize((w, h))
    draw_sheet(c, w, h, idx, "Utility corridor", idx)
    c.showPage()
c.save()

print("generated", sorted(os.listdir(OUT)))
