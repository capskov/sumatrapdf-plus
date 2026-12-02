"""Generate a PDF with a REAL cryptographic signature (ByteRange + CMS).

Creates a throwaway self-signed certificate at runtime (never committed),
signs a two-page test PDF with pyHanko, and validates the result.
Usage: python gen_signed_pdf.py <output.pdf>
"""
import datetime
import io
import sys

import pymupdf
from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import rsa
from cryptography.x509.oid import NameOID

from pyhanko.pdf_utils.incremental_writer import IncrementalPdfFileWriter
from pyhanko.sign import signers
from pyhanko.sign.validation import validate_pdf_signature


def make_cert():
    key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    name = x509.Name([
        x509.NameAttribute(NameOID.COMMON_NAME, "SumatraPDF Plus Local Test Signer"),
        x509.NameAttribute(NameOID.ORGANIZATION_NAME, "Local P0 Test Only"),
    ])
    now = datetime.datetime.now(datetime.timezone.utc)
    cert = (
        x509.CertificateBuilder()
        .subject_name(name)
        .issuer_name(name)
        .public_key(key.public_key())
        .serial_number(x509.random_serial_number())
        .not_valid_before(now - datetime.timedelta(days=1))
        .not_valid_after(now + datetime.timedelta(days=365))
        .add_extension(x509.BasicConstraints(ca=False, path_length=None), critical=True)
        .sign(key, hashes.SHA256())
    )
    return key, cert


def make_base_pdf():
    doc = pymupdf.open()
    for i in range(2):
        page = doc.new_page(width=595, height=842)
        page.insert_text((72, 100), f"SIGNED-TARGET-P{i + 1}", fontsize=20)
        page.insert_text((72, 140), "cryptographic signature test page", fontsize=11)
    page = doc[0]
    w = pymupdf.Widget()
    w.field_name = "Sig1"
    w.field_type = pymupdf.PDF_WIDGET_TYPE_SIGNATURE
    w.rect = pymupdf.Rect(72, 700, 272, 760)
    page.add_widget(w)
    data = doc.tobytes()
    doc.close()
    return data


def main():
    out = sys.argv[1]
    key, cert = make_cert()
    from asn1crypto import x509 as asn1x509, keys as asn1keys
    cert_asn1 = asn1x509.Certificate.load(cert.public_bytes(serialization.Encoding.DER))
    key_der = key.private_bytes(serialization.Encoding.DER, serialization.PrivateFormat.PKCS8,
                                serialization.NoEncryption())
    key_asn1 = asn1keys.PrivateKeyInfo.load(key_der)
    signer = signers.SimpleSigner(signing_cert=cert_asn1, signing_key=key_asn1, cert_registry=None)
    base = make_base_pdf()
    w = IncrementalPdfFileWriter(io.BytesIO(base))
    meta = signers.PdfSignatureMetadata(field_name="Sig1", md_algorithm="sha256")
    signed = signers.sign_pdf(w, meta, signer=signer)
    with open(out, "wb") as f:
        f.write(signed.getvalue())

    # validate
    import pymupdf as m
    doc = m.open(out)
    raw = open(out, "rb").read()
    assert b"/ByteRange" in raw, "no ByteRange"
    assert b"/adbe.pkcs7.detached" in raw or b"/ETSI.CAdES.detached" in raw, "no CMS subfilter"
    print("pages", doc.page_count, "bytes", len(raw))
    print("ByteRange present:", b"/ByteRange" in raw)
    doc.close()

    from pyhanko.pdf_utils.reader import PdfFileReader
    r = PdfFileReader(io.BytesIO(raw))
    sigs = r.embedded_signatures
    print("embedded signatures:", len(sigs))
    status = validate_pdf_signature(sigs[0], skip_diff=True)
    print("intact:", status.intact, "valid:", status.valid, "trusted:", status.trusted)
    print("summary:", status.summary())


if __name__ == "__main__":
    main()