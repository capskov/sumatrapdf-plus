"""Inspect a saved PDF: page count, per-page /Rotate, extracted text of page 1.

usage: python tests/v103/inspect_pdf.py <file>
"""
import sys

import pymupdf


def main() -> int:
    path = sys.argv[1]
    doc = pymupdf.open(path)
    print(f"file={path}")
    print(f"pages={doc.page_count}")
    for i in range(min(doc.page_count, 3)):
        page = doc[i]
        print(f"page{i + 1}_rotate={page.rotation} text={page.get_text().strip()[:60]!r}")
    doc.close()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
