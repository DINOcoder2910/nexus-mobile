// The flow map's iPad and iPhone half (How Nexus works › Flow map, Sources/Screens/FlowMapView.swift) stays whole: every iPad or
// iPhone way's `code` (file::words) in Resources/Tools/guide/flowmap.json is still in the Swift, and every file that adds
// something new (store.add, IdeasFile.add, Brain.item, the backend's capture / brainCapture / captureApply, a new calendar event)
// is on the map or in notWaysMobile with its reason. The map is the laptop's docs/flowmap.json (nexus dev/unit-flowmap.mjs checks
// the laptop's half): edit it there and run `sh tools/features/copy.sh ../nexus`, or edit the copy here and copy it back.
//   node tools/flowmap/check.mjs
import fs from 'fs';
import path from 'path';
import { fileURLToPath } from 'url';

const root = path.join(path.dirname(fileURLToPath(import.meta.url)), '..', '..');
const map = JSON.parse(fs.readFileSync(path.join(root, 'Resources/Tools/guide/flowmap.json'), 'utf8'));
const bad = [];
const mapped = new Set(Object.keys(map.notWaysMobile ?? {}));
for (const w of map.ways) for (const c of w.code) {
  const [file, words] = c.split('::');
  if (!file.endsWith('.swift')) continue;
  mapped.add(file);
  const p = path.join(root, file);
  if (!fs.existsSync(p)) bad.push(`${w.id}: ${file} is gone`);
  else if (!fs.readFileSync(p, 'utf8').includes(words)) bad.push(`${w.id}: ${file} no longer has "${words}"`);
}
for (const f of Object.keys(map.notWaysMobile ?? {})) if (!fs.existsSync(path.join(root, f))) bad.push(`notWaysMobile ${f} is gone`);
const WRITERS = ['store.add(', 'IdeasFile.add(', 'Added.addIdea(', 'Added.line(', 'Brain.item(', 'call("capture"', 'call("brainCapture"', 'call("captureApply"', 'EKEventEditViewController'];
const walk = (dir, out = []) => { if (!fs.existsSync(dir)) return out; for (const e of fs.readdirSync(dir, { withFileTypes: true })) { const p = path.join(dir, e.name); if (e.isDirectory()) walk(p, out); else if (e.name.endsWith('.swift')) out.push(p); } return out; };
for (const dir of ['Sources', 'Widgets', 'Packages/NexusCore/Sources']) for (const p of walk(path.join(root, dir))) {
  const rel = path.relative(root, p).split(path.sep).join('/');
  const src = fs.readFileSync(p, 'utf8');
  const hit = WRITERS.find((x) => src.includes(x));
  if (hit && !mapped.has(rel)) bad.push(`${rel} adds things (${hit}): put it on the flow map (nexus docs/flowmap.json, then tools/features/copy.sh) or in notWaysMobile with why`);
}
for (const b of bad) console.log(`FAIL ${b}`);
console.log(`flow map: ${map.ways.length} ways, ${bad.length} problems`);
process.exit(bad.length ? 1 : 0);
