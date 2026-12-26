#!/usr/bin/env python3
"""The two books the UI tests read (Sources/Common/TestHooks+Books.swift, UITests/BooksTests.swift), from Lewis Carroll's words, which are
in the public domain: one with a cover and three chapters, one with neither a cover nor much in it.

    python3 tools/books/sample.py          writes Sources/Common/BookSamples.swift
"""
import base64
import io
import os
import struct
import zipfile
import zlib

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, '../../Sources/Common/BookSamples.swift')
WORDS = os.path.join(HERE, 'alice.txt')


def cover(w=240, h=360):
    """a green board with a frame and a pale disc, as a PNG"""
    rows = b''
    for y in range(h):
        line = bytearray()
        for x in range(w):
            frame = 14 <= x < w - 14 and 14 <= y < h - 14 and not (18 <= x < w - 18 and 18 <= y < h - 18)
            disc = (x - w / 2) ** 2 + (y - 130) ** 2 < 58 ** 2
            band = 236 <= y < 244 or 256 <= y < 262
            inside = 50 <= x < w - 50
            line.append(1 if frame or disc or (band and inside) else 0)
        rows += b'\0' + bytes(line)
    chunk = lambda t, d: struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t + d))
    return (b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 3, 0, 0, 0)) + chunk(b'PLTE', bytes([31, 92, 74, 240, 228, 196]))
            + chunk(b'IDAT', zlib.compress(rows, 9)) + chunk(b'IEND', b''))


def book(title, ident, chapters, picture=None):
    out = io.BytesIO()
    z = zipfile.ZipFile(out, 'w')

    def put(name, data, how=zipfile.ZIP_DEFLATED):
        # one fixed day, so the same words make the same file
        z.writestr(zipfile.ZipInfo(name, (2026, 12, 26, 0, 0, 0)), data, how, 9)
    put('mimetype', 'application/epub+zip', zipfile.ZIP_STORED)
    put('META-INF/container.xml', '<?xml version="1.0"?><container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles>'
        '<rootfile full-path="OPS/book.opf" media-type="application/oebps-package+xml"/></rootfiles></container>')
    items = ''.join(f'<item id="c{i}" href="c{i}.xhtml" media-type="application/xhtml+xml"/>' for i in range(len(chapters)))
    if picture:
        items += '<item id="cover" href="cover.png" media-type="image/png" properties="cover-image"/>'
        put('OPS/cover.png', picture)
    put('OPS/book.opf', '<?xml version="1.0"?><package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="id"><metadata '
        f'xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:identifier id="id">{ident}</dc:identifier><dc:title>{title}</dc:title><dc:creator>Lewis Carroll'
        f'</dc:creator><dc:language>en</dc:language></metadata><manifest>{items}<item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>'
        '</manifest><spine>' + ''.join(f'<itemref idref="c{i}"/>' for i in range(len(chapters))) + '</spine></package>')
    head = '<?xml version="1.0" encoding="UTF-8"?><html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops"><head><title>%s</title></head><body>'
    put('OPS/nav.xhtml', head % 'Contents' + '<nav epub:type="toc"><ol>' + ''.join(f'<li><a href="c{i}.xhtml">{n}</a></li>' for i, (n, _) in enumerate(chapters)) + '</ol></nav></body></html>')
    for i, (name, paras) in enumerate(chapters):
        put(f'OPS/c{i}.xhtml', head % name + f'<h1>{name}</h1>' + ''.join(f'<p>{p}</p>' for p in paras) + '</body></html>')
    z.close()
    return base64.b64encode(out.getvalue()).decode()


def main():
    chapters = []
    for line in open(WORDS, encoding='utf-8'):
        line = line.strip()
        if line.startswith('# '):
            chapters.append((line[2:], []))
        elif line:
            chapters[-1][1].append(line)
    alice = book('Alice’s Adventures in Wonderland', 'nexus-sample-alice', chapters[:3], cover())
    glass = book('Through the Looking-Glass', 'nexus-sample-glass', chapters[3:])
    with open(OUT, 'w', encoding='utf-8', newline='\n') as f:
        f.write('import Foundation\n\n/// The UI tests’ two books (public domain), written by tools/books/sample.py: don’t read or change it here.\nenum BookSamples {\n'
                f'    static let alice = Data(base64Encoded: "{alice}")!\n    static let glass = Data(base64Encoded: "{glass}")!\n}}\n')
    print(f'alice {len(alice) * 3 // 4} bytes, glass {len(glass) * 3 // 4} bytes')


main()
