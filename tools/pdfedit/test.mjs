// Checks Resources/PdfEdit/pdfedit.html in Chromium (as the iPad's web view runs it): lines of words found, words changed in the
// page's own drawing, a picture moved, header and page numbers, watermark, crop, labels, bookmarks, split, flatten, and Make a PDF
// from a note, a picture and a PDF. Run after build.mjs:  node test.mjs   (Playwright, as installed for the cloud threads)
import { createRequire } from 'node:module';
import { PDFDocument, StandardFonts, rgb } from 'pdf-lib';
import fs from 'node:fs';
import path from 'node:path';
import zlib from 'node:zlib';

const here = path.dirname(new URL(import.meta.url).pathname);
// Playwright from this folder, else where the cloud threads have it installed
const req = createRequire(import.meta.url);
const { chromium } = (() => { try { return req('playwright'); } catch { return req(path.join(process.env.NODE_PATH || '/opt/node22/lib/node_modules', 'playwright')); } })();
const page = path.resolve(here, '..', '..', 'Resources', 'PdfEdit', 'pdfedit.html');
let failed = 0;
const ok = (c, what) => { if (c) console.log('ok  ', what); else { failed++; console.log('FAIL', what); } };

// a two-page PDF: words in Helvetica and Times, and a small picture on page 1
const png = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAIAAAD91JpzAAAAFklEQVR4nGP8z8DAwMDAxMDAwMDAAAANHQEDasKb6QAAAABJRU5ErkJggg==', 'base64');
const doc = await PDFDocument.create();
const p1 = doc.addPage([595, 842]);
p1.drawText('Hello Nexus world', { x: 72, y: 700, size: 20, font: await doc.embedFont(StandardFonts.Helvetica), color: rgb(0.1, 0.1, 0.5) });
p1.drawText('Second line in Times', { x: 72, y: 650, size: 14, font: await doc.embedFont(StandardFonts.TimesRoman) });
p1.drawImage(await doc.embedPng(png), { x: 300, y: 400, width: 100, height: 100 });
doc.addPage([595, 842]).drawText('Page two', { x: 72, y: 700, size: 12, font: await doc.embedFont(StandardFonts.Helvetica) });
const pdf = Buffer.from(await doc.save({ useObjectStreams: false })).toString('base64');

// a page's drawing, inflated, to look for words in it
async function drawing(b64, i) {
  const d = await PDFDocument.load(Buffer.from(b64, 'base64'));
  const pg = d.getPage(i);
  const c = pg.node.Contents();
  const parts = c && 'asArray' in c ? c.asArray().map((r) => d.context.lookup(r)) : [c];
  const text = parts.map((s) => { const raw = Buffer.from(s.getContents()); try { return zlib.inflateSync(raw).toString('latin1'); } catch { return raw.toString('latin1'); } }).join('\n');
  // pdf-lib writes words as <hex>: read them back as letters too
  return text + '\n' + text.replace(/<([0-9A-Fa-f]+)>/g, (_, h) => Buffer.from(h, 'hex').toString('latin1'));
}

const browser = await chromium.launch();
const tab = await browser.newPage();
await tab.goto('file://' + page);
await tab.waitForFunction(() => window.nxReady === true);
const nx = (fn, ...args) => tab.evaluate(([f, a]) => window.nx[f](...a), [fn, args]);

const lines = await nx('lines', pdf, 0);
ok(lines.length === 2, `two lines on page 1 (${lines.length})`);
const l = lines[0];
ok(Math.abs(l.at[0] - 72) < 0.5 && Math.abs(l.at[1] - 700) < 0.5 && Math.abs(l.size - 20) < 0.1, 'first line starts at 72,700, size 20');
ok(l.family === 'sans' && lines[1].family === 'serif', 'fonts read as sans and serif');

const changed = await nx('words', pdf, { page: 0, at: l.at, dir: l.dir, width: l.width, height: l.height, size: l.size, was: 'Hello Nexus world', text: 'Goodbye', family: l.family, bold: false, italic: false, color: [0, 0, 0] });
const d0 = await drawing(changed.pdf, 0);
ok(!changed.covered && !d0.includes('Hello') && d0.includes('Goodbye'), 'words changed in the page itself');
ok((await nx('lines', changed.pdf, 0)).length === 2, 'still two lines after the change');

const pics = await nx('pictures', pdf, 0);
ok(pics.length === 1 && Math.abs(pics[0].box[0] - 300) < 0.5, 'one picture at x 300');
const moved = await nx('picture', pdf, 0, 0, { kind: 'move', to: [100, 100, 150, 150] });
const pics2 = await nx('pictures', moved.pdf, 0);
ok(Math.abs(pics2[0].box[0] - 100) < 0.5 && Math.abs(pics2[0].box[2] - 150) < 0.5, 'picture moved and sized');
ok((await nx('pictures', (await nx('picture', pdf, 0, 0, { kind: 'delete' })).pdf, 0)).length === 0, 'picture deleted');

const hf = await nx('header', pdf, { pages: [0, 1], text: { bc: 'Page {n} of {total}' }, size: 10, color: [0, 0, 0], family: 'sans', margin: 36, first: 1 });
ok((await drawing(hf.pdf, 1)).includes('Page 2 of 2'), 'page numbers written');
const wm = await nx('mark', pdf, { pages: [0], text: 'DRAFT', size: 60, opacity: 0.3, angle: 45, behind: false });
ok((await drawing(wm.pdf, 0)).includes('DRAFT'), 'watermark written');
const cr = await nx('cropTo', pdf, [{ page: 0, box: [0.1, 0.1, 0.9, 0.9] }]);
const cb = (await PDFDocument.load(Buffer.from(cr.pdf, 'base64'))).getPage(0).getCropBox();
ok(Math.abs(cb.width - 595 * 0.8) < 1, 'page cropped');
const lb = await nx('labels', pdf, [{ from: 0, style: 'r', prefix: '', start: 1 }, { from: 1, style: 'D', prefix: '', start: 1 }]);
ok(Buffer.from(lb.pdf, 'base64').toString('latin1').includes('/PageLabels'), 'page labels written');
const bm = await nx('bookmarks', pdf, [{ title: 'Start', page: 0, kids: [{ title: 'Inside', page: 1, kids: [] }] }]);
ok(Buffer.from(bm.pdf, 'base64').toString('latin1').includes('/Outlines'), 'bookmarks written');
const sp = await nx('parts', pdf, { every: 1 });
ok(sp.parts.length === 2, 'split into two');
const fl = await nx('flat', pdf, { forms: true, marks: true });
ok(typeof fl.pdf === 'string', 'flatten runs');

const made = await nx('make', [
  { kind: 'md', text: '# A note\n\nSome **words** and a list:\n\n- one\n- two', title: 'Note' },
  { kind: 'picture', data: png.toString('base64') },
  { kind: 'pdf', data: pdf, title: 'Old' },
], { paper: 'a4', fit: 'page', name: 'Made' });
ok(made.pages === 4, `made 4 pages (${made.pages})`);
const web = await nx('webHtml', '<html><head><title>T</title></head><body><nav>menu</nav><article><p>Words <img src="/a.png"></p></article></body></html>', 'https://example.com/x');
ok(web.title === 'T' && !web.html.includes('menu') && web.html.includes('https://example.com/a.png'), 'web page words kept, menu out');

// written over (what the iPad asks when a change in place left the old words showing): a white box and the new words
const over = await nx('words', pdf, { page: 0, at: l.at, dir: l.dir, width: l.width, height: l.height, size: l.size, was: 'Hello Nexus world', text: 'Over', family: l.family, bold: false, italic: false, color: [0, 0, 0], cover: true });
const d1 = await drawing(over.pdf, 0);
ok(over.covered && d1.includes('Hello') && d1.includes('Over') && /1 1 1 rg/.test(d1.replace(/\s+/g, ' ')), 'written over: old words under white, new words on top');

await browser.close();
console.log(failed ? `${failed} failed` : 'all passed');
process.exit(failed ? 1 : 0);
