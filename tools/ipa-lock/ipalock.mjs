// The iPad app's builds, locked (docs/sync.md "The iPad app's builds"; Dec 22 2026, his word: no app anyone can download). nexus-mobile is
// public, so its CI locks each .ipa for one public key before anything leaves the Mac, and only the G14, which holds the private key
// (state/ipa-key.pem in the hub folder), opens it. The public key may be read by anyone: it only locks.
// A locked file: MAGIC, 2 bytes with the length of the wrapped key, the wrapped AES key (RSA-OAEP, SHA-256), a 12-byte nonce, the file
// under AES-256-GCM, its 16-byte tag. nexus-mobile's tools/ipa-lock/ipalock.mjs is a copy of this file (dev/unit-hub.mjs compares them).
import crypto from 'node:crypto';

const MAGIC = Buffer.from('NXIPA1\n');
const OAEP = { padding: crypto.constants.RSA_PKCS1_OAEP_PADDING, oaepHash: 'sha256' };

/** a new pair: the private key stays where the builds are opened, the public one goes to nexus-mobile's tools/ipa-lock/key.pub.pem */
export function newKeys() {
  return crypto.generateKeyPairSync('rsa', { modulusLength: 3072, publicKeyEncoding: { type: 'spki', format: 'pem' }, privateKeyEncoding: { type: 'pkcs8', format: 'pem' } });
}
export function lock(data, publicKey) {
  const key = crypto.randomBytes(32), nonce = crypto.randomBytes(12);
  const wrapped = crypto.publicEncrypt({ key: publicKey, ...OAEP }, key);
  const len = Buffer.alloc(2); len.writeUInt16BE(wrapped.length);
  const c = crypto.createCipheriv('aes-256-gcm', key, nonce);
  const body = Buffer.concat([c.update(data), c.final()]);
  return Buffer.concat([MAGIC, len, wrapped, nonce, body, c.getAuthTag()]);
}
export function unlock(file, privateKey) {
  const at = MAGIC.length + 2;
  if (file.length < at + 28 || !file.subarray(0, MAGIC.length).equals(MAGIC)) throw new Error('this is not a locked build');
  const body = at + file.readUInt16BE(MAGIC.length);
  if (file.length < body + 28) throw new Error('the locked build is cut short');
  let key;
  try { key = crypto.privateDecrypt({ key: privateKey, ...OAEP }, file.subarray(at, body)); } catch { throw new Error('the build is locked for another key'); }
  const d = crypto.createDecipheriv('aes-256-gcm', key, file.subarray(body, body + 12));
  d.setAuthTag(file.subarray(file.length - 16));
  try { return Buffer.concat([d.update(file.subarray(body + 12, file.length - 16)), d.final()]); } catch { throw new Error('the locked build is damaged'); }
}
