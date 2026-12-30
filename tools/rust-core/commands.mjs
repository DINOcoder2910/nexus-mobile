// Whether the shared core has every command the app's Swift asks it for. A core built from a nexus branch that lacks another branch's
// commands compiles and starts, and a screen that asks for one of them only stays empty: on Dec 27 2026 cards on boards had no words
// for that reason (no cardNotes), and it took a Mac run to see it. copy.sh runs this before it builds the library; by itself:
//   node tools/rust-core/commands.mjs ../nexus
import { readFileSync, readdirSync } from 'node:fs';
import { join, relative } from 'node:path';
import { fileURLToPath } from 'node:url';

const here = fileURLToPath(new URL('../../', import.meta.url));
const nexus = process.argv[2] ?? join(here, '../nexus');

const read = (dir, end) => readdirSync(dir, { withFileTypes: true, recursive: true })
  .filter((e) => e.isFile() && e.name.endsWith(end))
  .map((e) => [join(e.parentPath, e.name), readFileSync(join(e.parentPath, e.name), 'utf8')]);

const rust = read(join(nexus, 'desktop/backend/src'), '.rs').filter(([f]) => !f.endsWith('_test.rs')).map(([, s]) => s).join('\n');

// SharedBackend.shared.call("name"…), the same inside SharedBackend's own extensions, and CardCommand("name"…). Screens with a `call`
// of their own (the PDF engine's, Mail's) ask something else, so theirs are not read.
const asks = /\b(?:SharedBackend\.shared\.call|CardCommand)\("([a-z][A-Za-z]+)"/g;
const inside = /\b(?:SharedBackend\.shared\.call|CardCommand|(?<![.\w])call)\("([a-z][A-Za-z]+)"/g;
const missing = new Map();
let n = 0;
for (const dir of ['Sources', 'Packages/NexusCore/Sources/NexusCore']) {
  for (const [f, s] of read(join(here, dir), '.swift')) {
    for (const m of s.matchAll(/^(public )?extension SharedBackend\b/m.test(s) ? inside : asks)) {
      n++;
      if (!rust.includes(`"${m[1]}"`)) missing.set(m[1], `${relative(here, f)}:${s.slice(0, m.index).split('\n').length}`);
    }
  }
}
for (const [c, at] of missing) console.log(`the core at ${nexus} has no "${c}" (${at})`);
if (missing.size) {
  console.log('Merge the nexus branch that has it into the one you build from (git log -S finds it), then build again.');
  process.exit(1);
}
console.log(`the core has every command the app asks for (${n} places)`);
