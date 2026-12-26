// Copies what the app carries of Studio's forms from a nexus checkout (its desktop/tools/formpage.mjs builds both; docs/studio.md there):
// the results' rules (NexusCore Resources/formcore.js, StudioFormCore.swift) and the page to fill one in (Resources/Tools/form-fill.html).
//   node tools/studio/forms.mjs [nexus]           builds and copies them (default ../nexus, with npm ci done in its desktop/)
//   node tools/studio/forms.mjs --check [nexus]   says when the copies here are not what that nexus would build
import { execFileSync } from 'child_process';
import fs from 'fs';
import os from 'os';
import path from 'path';
import { fileURLToPath } from 'url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..'), args = process.argv.slice(2), check = args.includes('--check');
const from = path.resolve(args.find((a) => !a.startsWith('--')) ?? path.join(root, '../nexus')), out = fs.mkdtempSync(path.join(os.tmpdir(), 'studio-forms-'));
execFileSync('node', [path.join(from, 'desktop/tools/formpage.mjs'), out], { stdio: ['ignore', 'ignore', 'inherit'] });
const TO = { 'formcore.js': 'Packages/NexusCore/Sources/NexusCore/Resources/formcore.js', 'form-fill.html': 'Resources/Tools/form-fill.html' };
const version = (t) => /version=(\w+)/.exec(t ?? '')?.[1] ?? 'none';
let stale = 0;
for (const [f, to] of Object.entries(TO)) {
  const fresh = fs.readFileSync(path.join(out, f), 'utf8'), at = path.join(root, to), had = fs.existsSync(at) ? fs.readFileSync(at, 'utf8') : null;
  if (check) { if (fresh !== had) { stale++; console.log(`${to} is stale: version ${version(had)} here, ${version(fresh)} in nexus. Run node tools/studio/forms.mjs`); } } else { fs.writeFileSync(at, fresh); console.log(`${to}, version ${version(fresh)}`); }
}
fs.rmSync(out, { recursive: true, force: true });
if (check && !stale) console.log('The forms here are what nexus builds.');
process.exit(stale ? 1 : 0);
