import pymupdf, sys

path = sys.argv[1] if len(sys.argv) > 1 else r"F:\AI\sumatrapdf-plus-dev\testdata\cap-engineering\save-test.pdf"
doc = pymupdf.open(path)
print("pages", doc.page_count)
for i in range(doc.page_count):
    p = doc.load_page(i)
    print(i + 1, "size", tuple(round(v, 1) for v in p.rect), "rot", p.rotation,
          "drawings", len(p.get_drawings()), "text", p.get_text().strip().split("\n")[0][:40])
print("toc", doc.get_toc()[:8])
print("links p1", len(doc.load_page(0).get_links()))
