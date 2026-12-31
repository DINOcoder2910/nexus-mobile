// Resources/Tools/onenote.html in Chromium, with a stand-in for the app at the other end (the backend's onenote* commands over a data
// folder in memory), on nexus dev/fixture-onenote: what comes out is what nexus dev/unit-onenote.mjs expects of the importer.
//   node test.mjs <path to nexus> [--write]    (Playwright; --write: the boards again as NexusCore's fixture, OneNoteImportTests)
import fs from 'node:fs';
import path from 'node:path';
import { createRequire } from 'node:module';
import { fileURLToPath, pathToFileURL } from 'node:url';

const { chromium } = createRequire(import.meta.url)('playwright');
const here = path.dirname(fileURLToPath(import.meta.url));
const root = path.resolve(here, '..', '..');
const nexus = path.resolve(process.argv.slice(2).find((a) => !a.startsWith('--')) || path.join(root, '..', 'nexus'));
const FIX = path.join(nexus, 'dev', 'fixture-onenote', 'Class notes');
let bad = 0;
const eq = (name, got, want) => { const g = JSON.stringify(got), w = JSON.stringify(want); if (g !== w) { bad++; console.log('FAIL', name, '\n  got ', g, '\n  want', w); } };

const walk = (d = '') => fs.readdirSync(path.join(FIX, d), { withFileTypes: true }).flatMap((e) => (e.isDirectory() ? walk(d + e.name + '/') : [d + e.name]));
const disk = new Map(), dirs = new Set();
let asked = [], ended = null;
// what the app answers (nexus desktop/backend/src/onenote.rs)
const app = {
  onenoteRead: ({ path: p }) => { if (p === 'gone.one') throw new Error('gone.one is not in the file.'); return { data: fs.readFileSync(path.join(FIX, p)).toString('base64') }; },
  onenoteExists: ({ path: p }) => disk.has(p) || dirs.has(p),
  onenoteMkdir: ({ path: p }) => { while (p) { dirs.add(p); p = p.includes('/') ? p.replace(/\/[^/]*$/, '') : ''; } return true; },
  onenoteWrite: ({ files }) => {
    for (const f of files) { if (disk.has(f.path)) throw new Error(f.path + ' is already there'); disk.set(f.path, f.text ?? Buffer.from(f.data, 'base64')); }
    return { wrote: files.length };
  },
};

const browser = await chromium.launch();
try {
  const job = async (o) => {
    const page = await browser.newPage();
    asked = []; ended = null;
    page.on('pageerror', (e) => { ended = { what: 'error', data: 'page: ' + e.message }; });
    await page.exposeFunction('appSays', (text) => {
      const m = JSON.parse(text);
      asked.push(m);
      if (m.what === 'io') return JSON.stringify(app[m.cmd](m.args));
      if (m.what !== 'progress') ended = m;
      return 'null';
    });
    await page.addInitScript(() => { window.webkit = { messageHandlers: { nexus: { postMessage: (t) => window.appSays(t) } } }; });
    await page.goto(pathToFileURL(path.join(root, 'Resources', 'Tools', 'onenote.html')).href);
    await page.evaluate((x) => window.nxOneNote.start(x), o);
    for (let i = 0; i < 600 && !ended; i++) await new Promise((r) => setTimeout(r, 50));
    await page.close();
    return ended;
  };
  const files = walk().filter((p) => /\.(one|onetoc2)$/.test(p));
  const open = { name: 'Class notes', one: false, files };

  const scan = await job({ t: 'scan', open });
  eq('scan', [scan.what, scan.data.notebook, scan.data.pages, scan.data.strokes, scan.data.one], ['done', 'Class notes', 6, 62, false]);
  eq('scan: sections in OneNote\'s order', scan.data.sections.map((s) => s.path), ['Attachment.one', 'Handwriting.one', 'New Section Group/New Section 1.one', 'New Section Group/New Section 2.one']);
  eq('scan: progress and nothing written', [asked.some((m) => m.data?.phase === 'scan' && m.data.section), asked.some((m) => /Write|Mkdir/.test(m.cmd))], [true, false]);

  const run = await job({ t: 'run', open, name: 'Class notes' });
  const r = run.data, has = (p) => disk.has(p), json = (p) => JSON.parse(disk.get(p));
  eq('run', [run.what, r.path, r.boards, r.failed, r.pages.length, r.notes.strokes], ['done', 'notebooks/Class notes', 6, [], 6, 62]);
  eq('order', json('notebooks/Class notes/notebook.json').order, ['Attachment', 'Handwriting', 'New Section Group']);
  eq('boards', [has('notebooks/Class notes/Handwriting/Test Page.board/board.json'), has('notebooks/Class notes/Handwriting/Test Page 2.board/board.json')], [true, true]);
  eq('the attached file, byte for byte', [...disk].filter(([k, v]) => /\/Attachment\/.*\/files\//.test(k) && Buffer.isBuffer(v) && v.length > 0).length > 0, true);
  eq('progress', ['section', 'page', 'done'].every((p) => asked.some((m) => m.data?.phase === p)), true);
  if (process.argv.includes('--write')) {
    const to = path.join(root, 'Packages', 'NexusCore', 'Tests', 'NexusCoreTests', 'Fixtures', 'onenote');
    fs.rmSync(to, { recursive: true, force: true });
    // (one section with its ink, words and picture; who wrote the samples stays out)
    for (const [k, was] of disk) {
      if (!/^notebooks\/Class notes\/(Handwriting\/|notebook\.json)/.test(k)) continue;
      const v = k.endsWith('/board.json') ? was.replace(/,\s*"author": "[^"]*"/, '') : was;
      fs.mkdirSync(path.dirname(path.join(to, k)), { recursive: true }); fs.writeFileSync(path.join(to, k), v);
    }
    fs.writeFileSync(path.join(to, 'result.json'), JSON.stringify({ scan: scan.data, run: r }, null, 1) + '\n');
    fs.copyFileSync(path.join(FIX, '..', 'LICENSE-MIT'), path.join(to, 'LICENSE-MIT'));
    console.log('wrote the fixture');
  }

  const again = await job({ t: 'run', open, name: 'Class notes' });
  eq('a name in use gets " 2"', again.data.path, 'notebooks/Class notes 2');
  const one = await job({ t: 'run', open: { name: 'Handwriting.one', one: true, files: ['Handwriting.one'] }, name: 'Biology' });
  eq('one section is the notebook', [one.data.path, has('notebooks/Biology/Test Page.board/board.json')], ['notebooks/Biology', true]);
  const part = await job({ t: 'run', open: { name: 'Mixed', one: false, files: ['gone.one', 'Handwriting.one'] }, name: 'Mixed' });
  eq('a section that can\'t be read is left out', [part.data.failed.map((f) => f.section), part.data.boards], [['gone'], 2]);
  app.onenoteWrite = () => { throw new Error('the disk is full'); };
  const full = await job({ t: 'run', open, name: 'Full' });
  eq('an error of the app ends it with its words', [full.what, /the disk is full/.test(full.data)], ['error', true]);
} finally { await browser.close(); }
console.log(bad ? `${bad} failed` : 'onenote.html: all as nexus dev/unit-onenote.mjs expects');
process.exit(bad ? 1 : 0);
