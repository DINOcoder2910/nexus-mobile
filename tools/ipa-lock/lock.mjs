// Locks the built .ipa files for the one computer that installs them (build.yml, Dec 22 2026: this repository is public, the app is not
// for download). `node tools/ipa-lock/lock.mjs a.ipa b.ipa` writes a.ipa.locked and b.ipa.locked and takes the open files away, so no
// later step can upload one. key.pub.pem only locks; the key that opens them is on the G14 (nexus docs/sync.md "The iPad app's builds").
// ipalock.mjs is a copy of nexus's renderer/src/sync/ipalock.js: change it there first, then copy it here.
import fs from 'node:fs';
import { lock } from './ipalock.mjs';

const pub = fs.readFileSync(new URL('./key.pub.pem', import.meta.url), 'utf8');
const files = process.argv.slice(2);
if (!files.length) throw new Error('name the .ipa files to lock');
for (const f of files) {
  const data = fs.readFileSync(f);
  fs.writeFileSync(f + '.locked', lock(data, pub));
  fs.rmSync(f);
  console.log(`${f}.locked (${(data.length / 1e6).toFixed(1)} MB)`);
}
