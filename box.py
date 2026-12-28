"""box.py key|open|seal: a one-time X25519 lock"""
import base64, os, sys
from cryptography.hazmat.primitives.asymmetric.x25519 import X25519PrivateKey as K, X25519PublicKey as P
from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from cryptography.hazmat.primitives.kdf.hkdf import HKDF
from cryptography.hazmat.primitives.hashes import SHA256
from cryptography.hazmat.primitives.serialization import Encoding as E, PublicFormat as F, PrivateFormat as R, NoEncryption as N
def key(priv, pub): return HKDF(SHA256(), 32, None, b"box").derive(K.from_private_bytes(open(priv, "rb").read()).exchange(P.from_public_bytes(pub)))
raw = lambda k: k.public_key().public_bytes(E.Raw, F.Raw)
a = sys.argv[1:]
if a[0] == "key": k = K.generate(); open(a[1], "wb").write(k.private_bytes(E.Raw, R.Raw, N())); print(base64.b64encode(raw(k)).decode())
else:
    priv, src, dst = a[1:4]; d = open(src, "rb").read()
    if a[0] == "seal": n = os.urandom(12); me = raw(K.from_private_bytes(open(priv, "rb").read())); open(dst, "wb").write(me + n + AESGCM(key(priv, base64.b64decode(a[4]))).encrypt(n, d, None))
    else: open(dst, "wb").write(AESGCM(key(priv, d[:32])).decrypt(d[32:44], d[44:], None))
