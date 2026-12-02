"""Generate P0 page-edit regression PDFs.

All documents are synthetic; no user drawings or paths are embedded.
Run: python tests/gen_p0_testdata.py
"""
import os
import pymupdf as fitz


OUT = os.path.join(os.path.dirname(__file__), "..", "testdata", "cap-engineering")
os.makedirs(OUT, exist_ok=True)


def draw_page(doc, title, subtitle, size=fitz.paper_size("a4"), rotate=0):
    page = doc.new_page(width=size[0], height=size[1])
    if rotate:
        page.set_rotation(rotate)
    # Border and vector "drawing" so rasterization is easy to detect.
    page.draw_rect(fitz.Rect(28, 28, size[0] - 28, size[1] - 28), color=(0.1, 0.25, 0.5), width=0.8)
    for i in range(7):
        y = 120 + i * 55
        page.draw_line(fitz.Point(70, y), fitz.Point(size[0] - 70, y + 18), color=(0.2, 0.45, 0.75), width=1)
    page.insert_text((60, 70), title, fontsize=20, color=(0.08, 0.2, 0.4))
    page.insert_text((60, 96), subtitle, fontsize=10, color=(0.2, 0.2, 0.2))
    page.insert_text((60, size[1] - 50), "PAGE %s | synthetic vector engineering sample" % title,
                     fontsize=8, color=(0.3, 0.3, 0.3))
    return page


def make_target():
    doc = fitz.open()
    for i in range(6):
        draw_page(doc, "TARGET-P%d" % (i + 1), "target page %d of 6" % (i + 1))
    # Internal link on every page to the next page, wraps at the end.
    for i, page in enumerate(doc):
        target = (i + 1) % 6
        page.insert_link({
            "kind": fitz.LINK_GOTO,
            "from": fitz.Rect(60, 120, 260, 150),
            "page": target,
            "to": fitz.Point(0, 0),
        })
    doc.set_toc([[1, "TARGET-P1", 1], [1, "TARGET-P2", 2], [1, "TARGET-P3", 3],
                 [1, "TARGET-P4", 4], [1, "TARGET-P5", 5], [1, "TARGET-P6", 6]])
    doc.save(os.path.join(OUT, "p0-target.pdf"), garbage=3, deflate=True)
    doc.close()


def make_source():
    doc = fitz.open()
    for i in range(5):
        draw_page(doc, "SOURCE-P%d" % (i + 1), "source page %d of 5" % (i + 1))
    doc.save(os.path.join(OUT, "p0-source.pdf"), garbage=3, deflate=True)
    doc.close()


def make_mismatch():
    doc = fitz.open()
    for i in range(2):
        draw_page(doc, "A3-LAND-%d" % (i + 1), "A3 landscape page", size=fitz.paper_size("a3"))
    doc.save(os.path.join(OUT, "p0-mismatch-a3.pdf"), garbage=3, deflate=True)
    doc.close()


def make_signed():
    doc = fitz.open()
    for i in range(6):
        draw_page(doc, "SIGNED-P%d" % (i + 1), "signed document page %d" % (i + 1))
    page = doc[5]
    widget = fitz.Widget()
    widget.field_type = fitz.PDF_WIDGET_TYPE_SIGNATURE
    widget.field_name = "Signature1"
    widget.rect = fitz.Rect(300, 600, 540, 660)
    page.add_widget(widget)
    doc.save(os.path.join(OUT, "p0-signed.pdf"), garbage=3, deflate=True)
    doc.close()


def make_large_insert_source():
    doc = fitz.open()
    for i in range(500):
        page = doc.new_page(width=fitz.paper_size("a4")[0], height=fitz.paper_size("a4")[1])
        page.draw_rect(fitz.Rect(20, 20, 575, 822), color=(0.2, 0.3, 0.6), width=0.5)
        for j in range(4):
            y = 90 + j * 160
            page.draw_line(fitz.Point(40, y), fitz.Point(555, y + 30), color=(0.2, 0.5, 0.8), width=0.7)
        page.insert_text((50, 60), "BULK-SOURCE-%03d" % (i + 1), fontsize=12, color=(0.1, 0.2, 0.4))
    doc.save(os.path.join(OUT, "p0-bulk-500.pdf"), garbage=3, deflate=True)
    doc.close()


def make_500p():
    doc = fitz.open()
    for i in range(500):
        page = doc.new_page(width=fitz.paper_size("a3")[0], height=fitz.paper_size("a3")[1])
        page.draw_rect(fitz.Rect(24, 24, 1166, 818), color=(0.2, 0.3, 0.55), width=0.7)
        # A light CAD-like grid, unique label per page.
        for x in range(60, 1150, 90):
            page.draw_line(fitz.Point(x, 50), fitz.Point(x, 790), color=(0.75, 0.82, 0.9), width=0.35)
        for y in range(60, 780, 70):
            page.draw_line(fitz.Point(40, y), fitz.Point(1150, y), color=(0.75, 0.82, 0.9), width=0.35)
        for k in range(3):
            y = 180 + k * 210
            page.draw_line(fitz.Point(100, y), fitz.Point(1080, y + 60), color=(0.15, 0.4, 0.75), width=1.2)
        page.insert_text((70, 70), "PERF-500 SHEET %03d" % (i + 1), fontsize=16, color=(0.08, 0.2, 0.4))
        page.insert_text((70, 800), "synthetic A3 engineering drawing, page %d of 500" % (i + 1),
                         fontsize=7, color=(0.35, 0.35, 0.35))
    doc.set_toc([[1, "PERF-500 SHEET %03d" % (i + 1), i + 1] for i in range(500)])
    doc.save(os.path.join(OUT, "perf-500p.pdf"), garbage=3, deflate=True)
    doc.close()


if __name__ == "__main__":
    make_target()
    make_source()
    make_mismatch()
    make_signed()
    make_large_insert_source()
    make_500p()
    for name in ("p0-target.pdf", "p0-source.pdf", "p0-mismatch-a3.pdf", "p0-signed.pdf",
                 "p0-bulk-500.pdf", "perf-500p.pdf"):
        path = os.path.join(OUT, name)
        doc = fitz.open(path)
        print("%-22s pages=%3d size=%d" % (name, doc.page_count, os.path.getsize(path)))
        doc.close()
