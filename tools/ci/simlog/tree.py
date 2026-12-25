"""The files inside an .xcresult's diagnostics (the app's prints, the simulator's logarchive), without Xcode.

    python3 -I tree.py <pad.xcresult> <empty folder>     (needs: pip install zstandard)

An .xcresult keeps each file as Data/data.0~<id> (zstd or plain); a folder is a JSON list of names there, and refs.0~<id> has
its children's ids in the same order, 64 bytes each.
"""
import base64
import glob
import json
import os
import sys

import zstandard


def main(result, out):
    data = os.path.join(result, "Data")

    def load(i):
        with open(os.path.join(data, "data.0~" + i), "rb") as f:
            raw = f.read()
        try:
            return zstandard.ZstdDecompressor().decompressobj().decompress(raw)
        except zstandard.ZstdError:
            return raw

    def children(i):
        with open(os.path.join(data, "refs.0~" + i), "rb") as f:
            raw = f.read()
        n = len(raw) // 66
        head = len(raw) - n * 66
        return [base64.urlsafe_b64encode(raw[head + k * 66 + 2:head + k * 66 + 66]).decode() for k in range(n)]

    def walk(i, to):
        os.makedirs(to, exist_ok=True)
        for entry, child in zip(json.loads(load(i)), children(i)):
            name = os.path.basename(entry["name"])
            if name in ("", ".", ".."):
                continue
            path = os.path.join(to, name)
            if entry["type"] == 2:
                walk(child, path)
            else:
                with open(path, "wb") as f:
                    f.write(load(child))

    ids = [os.path.basename(f)[len("data.0~"):] for f in glob.glob(os.path.join(data, "data.0~*"))]
    # (a name and its type come in either order)
    folders = [i for i in ids if load(i)[:8] in (b'[{"type"', b'[{"name"') and os.path.exists(os.path.join(data, "refs.0~" + i))]
    inside = {c for i in folders for c in children(i)}
    for n, i in enumerate(i for i in folders if i not in inside):
        walk(i, os.path.join(out, str(n)))


main(sys.argv[1], sys.argv[2])
