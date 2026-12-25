// The shared pieces guard finds each kind of look-alike and leaves the look-alikes of the look-alikes. Run: node tools/reuse/test.mjs
import { mkdtempSync, mkdirSync, writeFileSync, rmSync } from 'node:fs';
import { join } from 'node:path';
import { tmpdir } from 'node:os';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const root = mkdtempSync(join(tmpdir(), 'reuse-'));
mkdirSync(join(root, 'Sources/Screens'), { recursive: true });
const run = (code) => {
  writeFileSync(join(root, 'Sources/Screens/New.swift'), code);
  const r = spawnSync(process.execPath, [fileURLToPath(new URL('check.mjs', import.meta.url)), root], { encoding: 'utf8' });
  return { code: r.status, rules: [...r.stdout.matchAll(/^FAIL ([^:]+):/gm)].map((m) => m[1]).join(',') };
};
const chip = (words) => `${words}.font(.nx(.caption))\n    .padding(.horizontal, 7).padding(.vertical, 2)\n    .background(Kit.hover, in: Capsule())`;
const cases = [
  ['task row', 'HStack { TickRing(task: t); Text(t.text) }'],
  ['task row', 'Image(systemName: r.done ? "checkmark.circle" : "circle")'],
  ['on/off style', 'struct Slidy: ToggleStyle {'],
  ['chip', chip('Text(word)')],
  ['undo bar', 'Button("Undo") { back() }'],
  ['undo bar', 'struct MyToast: View {'],
  ['spinner with words', 'HStack { ProgressView().controlSize(.small); Text("Reading") }'],
  ['spinner with words', 'ProgressView()\n    Text("Reading")'],
  ['raw colour', 'let c = Color(red: 1, green: 0, blue: 0)'],
  ['raw colour', 'let c = Theme.dynamic(light: "#112233", dark: "#445566")'],
  ['', '// Button("Undo") and "#112233" in a comment'],
  ['', chip('Text("\\(count)")')],
  ['', `Button { go() } label: {\n    ${chip('Text(word)')}\n}`],
  ['', 'ProgressView().controlSize(.small)'],
  ['', 'TaskRow(task: t)\nChip(text: "45m")\nvar toast = NexusStore.Toast(message: said)'],
];
let bad = 0;
for (const [want, code] of cases) {
  const got = run(code);
  if (got.rules !== want || got.code !== (want ? 1 : 0)) { bad++; console.log(`FAIL wanted "${want}", got "${got.rules}" (exit ${got.code}):\n${code}`); }
}
rmSync(root, { recursive: true });
console.log(bad ? `${bad} failed` : `${cases.length} cases pass`);
process.exit(bad ? 1 : 0);
