// Checks what engine-scans.js puts on window.nx, in Chromium as the iPad's web view runs it: a skewed scan straightened (and an
// ordinary page left alone, Stop kept), an archive copy made with a font put in, a digital ID made, a PDF signed twice, certified and
// signed in an empty field, every signature checked, and one changed byte caught. PDFKit's part (a page drawn to pixels) is pdf.js's
// here. Run after build.mjs:  node test-scans.mjs <path to nexus>
import { createRequire } from 'node:module';
import { build } from 'esbuild';
import { PDFDocument, PDFName, PDFString, StandardFonts } from 'pdf-lib';
import path from 'node:path';

const here = path.dirname(new URL(import.meta.url).pathname);
const nexus = path.resolve(process.argv[2] || '../../../nexus');
const req = createRequire(import.meta.url);
const { chromium } = (() => { try { return req('playwright'); } catch { return req(path.join(process.env.NODE_PATH || '/opt/node22/lib/node_modules', 'playwright')); } })();
const page = path.resolve(here, '..', '..', 'Resources', 'PdfEdit', 'pdfedit.html');
let failed = 0;
const ok = (c, what) => { if (c) console.log('ok  ', what); else { failed++; console.log('FAIL', what); } };
const b64 = (u) => Buffer.from(u).toString('base64');

// pdf.js in PDFKit's place: PdfEngine.swift's answer to { what: 'draw' }
const stand = (await build({
  stdin: { resolveDir: path.join(nexus, 'desktop'), contents: `
    import * as pdfjs from 'pdfjs-dist';
    import * as worker from 'pdfjs-dist/build/pdf.worker.mjs';
    globalThis.pdfjsWorker = worker;
    window.notes = []; window.drawn = 0;
    window.nexusAsk = async (m) => {
      if (m.what === 'note') { window.notes.push(m.text); return {}; }
      if (window.stopAt && ++window.drawn >= window.stopAt) window.nxStop = true;
      const doc = await pdfjs.getDocument({ data: Uint8Array.from(atob(m.pdf), (c) => c.charCodeAt(0)) }).promise;
      const p = await doc.getPage(1), vp = p.getViewport({ scale: m.scale }), one = p.getViewport({ scale: 1 }), c = document.createElement('canvas');
      c.width = Math.round(vp.width); c.height = Math.round(vp.height);
      await p.render({ canvas: c, viewport: vp, background: '#fff' }).promise;
      const words = (await p.getTextContent()).items.filter((i) => i.str).map((i) => ({ str: i.str, x: i.transform[4] / one.width, y: 1 - (i.transform[5] + i.height) / one.height, w: i.width / one.width, h: i.height / one.height }));
      return { jpeg: c.toDataURL('image/jpeg', 0.95).split(',')[1], words };
    };` },
  bundle: true, write: false, format: 'iife', platform: 'browser', logLevel: 'error',
})).outputFiles[0].text;

const browser = await chromium.launch();
const tab = await browser.newPage();
await tab.goto('file://' + page);
await tab.waitForFunction(() => window.nxReady === true);
await tab.addScriptTag({ content: stand });
const nx = (fn, ...args) => tab.evaluate(([f, a]) => window.nx[f](...a), [fn, args]);
const why = (p) => p.then(() => '', (e) => e.message);
const hold = async (pdf) => { const n = 3 * 40000; for (let i = 0; i < pdf.length; i += n) await nx('hold', b64(pdf.subarray(i, i + n)), i === 0); return nx('holdDone'); };
const take = async () => { const out = []; for (let at = 0; ;) { const { data } = await nx('madePart', at); if (!data) break; const p = Buffer.from(data, 'base64'); out.push(p); at += p.length; } return Buffer.concat(out); };

ok((await nx('secure')).ok, 'a file page may use WebCrypto');

// ---------------------------------------------------------------- scans: two crooked pages with grey paper, then one with real words
const scan = Buffer.from(await tab.evaluate(() => {
  const c = document.createElement('canvas'); c.width = 1240; c.height = 1754;
  const g = c.getContext('2d');
  g.fillStyle = '#d8d2c0'; g.fillRect(0, 0, c.width, c.height);
  g.translate(620, 877); g.rotate(3 * Math.PI / 180); g.translate(-620, -877);
  g.fillStyle = '#222'; g.font = '30px sans-serif';
  for (let i = 0; i < 24; i++) g.fillText('The rate constant depends on temperature, line ' + (i + 1), 150, 200 + i * 56);
  return c.toDataURL('image/jpeg', 0.9).split(',')[1];
}), 'base64');
const sd = await PDFDocument.create(), img = await sd.embedJpg(scan);
for (let i = 0; i < 2; i++) sd.addPage([595, 842]).drawImage(img, { x: 0, y: 0, width: 595, height: 842 });
sd.addPage([595, 842]).drawText('An ordinary page with real words on it, not a scan at all.', { x: 60, y: 700, size: 14, font: await sd.embedFont(StandardFonts.Helvetica) });
const spdf = Buffer.from(await sd.save());
ok((await hold(spdf)).size === spdf.length, 'the PDF crossed in pieces');
const info = (await nx('scans')).pages;
ok(info.map((p) => p.scan).join() === 'true,true,false', `scans told from ordinary pages (${info.map((p) => p.scan)})`);
const all = { straighten: true, whiten: true, specks: true, trim: false };
await nx('cleanBefore', 0, 150);
const after = await nx('cleanAfter', 150, all);
ok(Math.abs(Math.abs(after.angle) - 3) < 0.4, `the preview turned it back 3 degrees (${after.angle})`);
const done = await nx('clean', [0, 1], all, true);
ok(done.made && done.done.join() === '0,1' && done.turned.length === 2, 'both scans cleaned');
const cleaned = await take();
ok((await PDFDocument.load(cleaned)).getPageCount() === 3, 'still three pages');
await hold(cleaned);
await nx('cleanBefore', 0, 150);
ok(Math.abs((await nx('cleanAfter', 150, all)).angle) < 0.3, 'and level now');
ok((await why(nx('letGo').then(() => nx('scans')))).includes('nothing is held'), 'let go of');
await hold(spdf);
await tab.evaluate(() => { window.stopAt = 2; window.drawn = 0; });
const half = await nx('clean', [0, 1], all, false);
await tab.evaluate(() => { window.stopAt = 0; });
ok(half.stopped && half.done.length === 1 && half.made, `Stop keeps what is done (${half.done.length})`);

// ---------------------------------------------------------------- the archive copy
const plain = await PDFDocument.create();
plain.addPage([595, 842]).drawText('Kept for fifty years', { x: 60, y: 700, size: 20, font: await plain.embedFont(StandardFonts.Helvetica) });
plain.catalog.set(PDFName.of('OpenAction'), plain.context.obj({ S: 'JavaScript', JS: PDFString.of('app.alert(1)') }));
const ppdf = Buffer.from(await plain.save());
await hold(ppdf);
const arch = await nx('archive');
const pdfa = (await take()).toString('latin1');
ok(!arch.no && arch.fonts.length === 1 && arch.pictures.length === 0, `PDF/A made, a font put in (${JSON.stringify(arch)})`);
ok(pdfa.includes('GTS_PDFA1') && pdfa.includes('pdfaid') && !pdfa.includes('app.alert'), 'it says PDF/A and nothing in it runs');
ok((await hold(Buffer.from('not a pdf'))) && (await nx('archive')).no?.includes('damaged'), 'a broken file says why not');

// ---------------------------------------------------------------- digital IDs
const id = await nx('idMake', { name: 'Test Signer', email: 't@example.com', org: '', password: 'pw12345' });
ok(id.about.name === 'Test Signer' && id.about.self, 'an ID made');
ok((await why(nx('idOpen', id.data, 'wrong'))).includes('doesn’t open'), 'a wrong password says so');
const signed = await nx('sign', b64(ppdf), id.data, 'pw12345', { page: 0, rect: [60, 100, 270, 160], reason: 'Agreed', place: 'London', show: { name: true, date: true, reason: true } });
const s1 = Buffer.from(signed.pdf, 'base64');
ok(s1.subarray(0, ppdf.length).equals(ppdf), 'signing only adds to the end');
let got = (await nx('signatures', signed.pdf)).signs;
ok(got.length === 1 && got[0].status === 'good' && got[0].who === 'Test Signer' && got[0].reason === 'Agreed' && got[0].page === 1, 'the signature holds');
const twice = await nx('sign', signed.pdf, id.data, 'pw12345', { page: 0, reason: '', place: '' });
got = (await nx('signatures', twice.pdf)).signs;
ok(got.length === 2 && got.every((s) => s.status === 'good'), 'a second one leaves the first good');
const bad = Buffer.from(s1), at = bad.indexOf('/MediaBox') + 12;
bad[at] = bad[at] === 48 ? 49 : 48;
ok((await nx('signatures', b64(bad))).signs[0].status !== 'good', 'one changed byte is caught');
const cert = await nx('sign', b64(ppdf), id.data, 'pw12345', { page: 0, certify: 1 });
ok((await nx('signatures', cert.pdf)).signs[0].certifies === 1, 'certified: no changes');
ok((await why(nx('sign', cert.pdf, id.data, 'pw12345', { page: 0 }))).includes('allowed no changes'), 'and then nobody else can sign');
// an empty signature field, found by where it is
const fd = await PDFDocument.load(ppdf), fp = fd.getPage(0);
const w = fd.context.register(fd.context.obj({ Type: 'Annot', Subtype: 'Widget', FT: 'Sig', T: PDFString.of('Parent'), Rect: [100, 300, 300, 350], P: fp.ref, F: 4 }));
fp.node.set(PDFName.of('Annots'), fd.context.obj([w]));
fd.catalog.set(PDFName.of('AcroForm'), fd.context.obj({ Fields: [w] }));
const fpdf = b64(await fd.save());
const fields = (await nx('signFields', fpdf)).fields;
ok(fields.length === 1 && fields[0].name === 'Parent' && !fields[0].signed && fields[0].page === 0, 'the empty field found');
const inField = await nx('sign', fpdf, id.data, 'pw12345', { fieldAt: { page: 0, rect: [100, 300, 300, 350] } });
ok((await nx('signatures', inField.pdf)).signs[0].field === 'Parent' && (await nx('signFields', inField.pdf)).fields[0].signed, 'signed in it');

await browser.close();
console.log(failed ? `${failed} failed` : 'all passed');
process.exit(failed ? 1 : 0);
