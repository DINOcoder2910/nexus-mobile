// Checks the reading and sheets half of Resources/PdfEdit (engine-reading.js, engine-translate.js) in Chromium, as the iPad's web
// view runs it: the mind map's question and answers, layers read, started, flattened and put back after a page moves to a new PDF,
// booklet and poster, and a whole translation (question, answer, one page, the PDF to save, right to left, Stop).
// Run after build.mjs:  node test-reading.mjs
import { createRequire } from 'node:module';
import { PDFDocument, PDFDict, PDFName, PDFString, StandardFonts } from 'pdf-lib';
import fs from 'node:fs';
import path from 'node:path';

const here = path.dirname(new URL(import.meta.url).pathname);
const req = createRequire(import.meta.url);
const { chromium } = (() => { try { return req('playwright'); } catch { return req(path.join(process.env.NODE_PATH || '/opt/node22/lib/node_modules', 'playwright')); } })();
let failed = 0;
const ok = (c, what) => { if (c) console.log('ok  ', what); else { failed++; console.log('FAIL', what); } };
const N = (s) => PDFName.of(s);
const b64 = async (d) => Buffer.from(await d.save({ useObjectStreams: false })).toString('base64');
const read = (s) => PDFDocument.load(Buffer.from(s, 'base64'));

const browser = await chromium.launch();
const tab = await browser.newPage();
tab.on('pageerror', (e) => ok(false, `page error: ${e.message}`));
await tab.goto('file://' + path.resolve(here, '..', '..', 'Resources', 'PdfEdit', 'pdfedit.html'));
await tab.waitForFunction(() => window.nxReady === true);
const nx = (fn, ...args) => tab.evaluate(([f, a]) => window.nx[f](...a), [fn, args]);
/** the words on a PDF's pages, by pdf.js in the page (which the translation brought) */
const wordsOf = (pdf, p) => tab.evaluate(async ([s, n]) => { const d = await window.nxrWords(s, n); return d; }, [pdf, p]);

// ---- mind map
const q = await nx('mapAsk', 'Kinetics', ['Rates of reaction', 'Catalysts']);
ok(q.system.includes('mind maps for a student') && q.prompt.includes('[Page 2]\nCatalysts') && q.prompt.includes('3 to 7 main branches') && q.read === 2, 'the question holds the pages and the laptop\'s words');
const answer = '{"subject":"Kinetics","branches":[{"text":"Rate","page":1,"children":[{"text":"Rate law","page":1,"children":[]}]},{"text":"Catalysts","page":2,"children":[]}]}';
const whole = (await nx('mapRead', '```json\n' + answer + '\n```', 'x', 2, 2)).map;
ok(whole.root.text === 'Kinetics' && whole.root.kids.length === 2 && whole.root.kids[0].kids[0].page === 1, 'a whole answer read');
const cut = (await nx('mapRead', answer.slice(0, 95), 'x', 2, 2)).map;
ok(cut?.root.kids[0].text === 'Rate', 'an answer cut off part way read');
ok((await nx('mapRead', '# Kinetics\n- Rate (p. 1)\n  - Rate law (p. 1)', 'x', 2, 2)).map.root.kids[0].kids[0].text === 'Rate law', 'an outline read');
ok((await nx('mapRead', 'Sorry, no.', 'x', 2, 2)).map === null, 'no map in an apology');

// ---- layers: two, the second hidden to start with
const plan = await PDFDocument.create();
{
  const c = plan.context, f = await plan.embedFont(StandardFonts.Helvetica);
  const make = (n) => c.register(c.obj({ Type: 'OCG', Name: PDFString.of(n) }));
  const walls = make('Walls'), wires = make('Wires');
  const pg = plan.addPage([400, 400]);
  pg.node.setFontDictionary(N('F1'), f.ref);
  pg.node.normalize();
  pg.node.Resources().set(N('Properties'), c.obj({ L1: walls, L2: wires }));
  pg.node.addContentStream(c.register(c.stream('/OC /L1 BDC BT /F1 20 Tf 50 300 Td (WALL) Tj ET EMC\n/OC /L2 BDC BT /F1 20 Tf 50 200 Td (WIRE) Tj ET EMC')));
  plan.catalog.set(N('OCProperties'), c.obj({ OCGs: [walls, wires], D: { Order: [walls, wires], OFF: [wires] } }));
}
const planPdf = await b64(plan);
const L = await nx('layers', planPdf);
ok(L.rows.map((r) => r.name).join() === 'Walls,Wires' && L.hidden.length === 1 && L.hidden[0] === L.rows[1].id, 'layers listed, the second hidden');
const turned = await nx('layersStart', planPdf, [L.rows[0].id]);
ok((await nx('layers', turned.pdf)).hidden[0] === L.rows[0].id, 'started the other way round');
const flat = await read((await nx('layersFlat', planPdf, L.hidden)).pdf);
ok(!flat.catalog.has(N('OCProperties')), 'flattened: no layers left');
ok(await nx('layersFlat', planPdf, ['99R']).then(() => false, () => true), 'a hidden layer that isn\'t in the PDF is refused, not kept');
ok(!(await read((await nx('layersOut', planPdf)).pdf)).catalog.has(N('OCProperties')) && (await nx('layersOut', (await nx('layersStart', planPdf, [])).pdf)).pdf === null, 'hidden layers taken out; nothing done when none is hidden');
const moved = await PDFDocument.create();
for (const p of await moved.copyPages(plan, [0])) moved.addPage(p);
const movedPdf = await b64(moved);
ok((await nx('layers', movedPdf)).rows.length === 0, '(a copied page loses the list of layers)');
const back = await nx('layers', (await nx('layersKeep', movedPdf, [planPdf])).pdf);
ok(back.rows.length === 2 && back.hidden[0] === back.rows[1].id, 'and it is put back, hidden ones hidden');

const made = await nx('layers', (await nx('make', [{ kind: 'pdf', data: planPdf, title: 'Plan' }], { paper: 'a4' })).pdf);
ok(made.rows.length === 2 && made.hidden[0] === made.rows[1].id, 'Make a PDF keeps a part\'s layers, hidden ones hidden');

// ---- booklet and poster
const five = await PDFDocument.create();
for (let i = 0; i < 5; i++) five.addPage([612, 792]).drawText(`Page ${i + 1}`, { x: 60, y: 700 });
const fivePdf = await b64(five);
const book = await read((await nx('booklet', fivePdf, [0, 1, 2, 3, 4], [{ sheet: 0, back: false, left: -1, right: 0 }, { sheet: 0, back: true, left: 1, right: -1 }, { sheet: 1, back: false, left: -1, right: 2 }, { sheet: 1, back: true, left: 3, right: 4 }], 'letter')).pdf);
const drawn = (d, i) => d.getPage(i).node.Resources()?.lookupMaybe(N('XObject'), PDFDict)?.keys().length ?? 0;
ok(book.getPageCount() === 4 && book.getPage(0).getWidth() === 792 && drawn(book, 0) === 1 && drawn(book, 3) === 2, 'booklet: four sides on wide sheets, blanks left blank');
const po = await nx('poster', fivePdf, 0, 2, 'letter', 'auto');
ok(po.cols === 2 && (await read(po.pdf)).getPageCount() === po.cols * po.rows, `poster over ${po.cols} by ${po.rows}`);

// ---- translation
const long = await PDFDocument.create();
{
  const f = await long.embedFont(StandardFonts.Helvetica), b = await long.embedFont(StandardFonts.HelveticaBold);
  for (let i = 0; i < 2; i++) {
    const p = long.addPage([595, 842]);
    p.drawText(`Chapter ${i + 1} of the worksheet`, { x: 72, y: 760, size: 20, font: b });
    ['A catalyst gives the reaction another route with a', 'lower activation energy, so more of the collisions', `succeed in each second. Part ${i + 1} explains it.`].forEach((t, k) => p.drawText(t, { x: 72, y: 700 - k * 16, size: 12, font: f }));
  }
}
const longPdf = await b64(long);
/** runs a translation to its end as PdfBeside.swift does; `say` gives the answer for a piece */
async function translate(key, lang, say) {
  await nx('trStart', key, longPdf, lang, 'Worksheet', 1);
  const pages = [];
  for (let i = 0; i < 20; i++) {
    const s = await nx('trStep', key);
    pages.push(...s.fresh);
    if (s.ask) {
      const parts = [...s.ask.prompt.matchAll(/^\[(\d+)\] (.*)$/gm)];
      await nx('trGive', key, `${parts.map((m) => `[${m[1]}] ${say(m[2])}`).join('\n')}\n[end]`, 1);
    } else if (!s.running) return { ...s, fresh: pages };
  }
  return { fresh: pages };
}
const t = await translate('a', 'Spanish', (s) => (s.startsWith('Chapter') ? 'Capítulo de la hoja' : 'Un catalizador ofrece a la reacción otra ruta con menor energía de activación.'));
ok(t.fresh.join() === '1,2' && !t.trouble && t.missing === 0, `both pages translated (${t.fresh}; ${t.trouble ?? ''})`);
const one = await nx('trPage', 'a', 2);
ok((await read(one.pdf)).getPageCount() === 1, 'a page alone, for the screen');
const w1 = await wordsOf(one.pdf, 1);
ok(/Capítulo/.test(w1) && /catalizador/.test(w1) && !/Chapter|catalyst/.test(w1), `its words are the translation (${w1.slice(0, 60)})`);
const all = await nx('trWhole', 'a');
ok(/catalizador/.test(await wordsOf(all.pdf, 1)) && (await read(all.pdf)).getPageCount() === 2, 'the whole PDF saved with its translation');
await translate('b', 'Arabic', () => 'المحفز يعطي التفاعل طريقا آخر بطاقة تنشيط أقل');
const ar = await nx('trPage', 'b', 1);
ok((await read(ar.pdf)).getPageCount() === 1 && /[\u0600-\u06ff]/.test(await wordsOf(ar.pdf, 1)), 'right to left written, and still words');
fs.mkdirSync(path.join(here, 'test-out'), { recursive: true });
for (const [n, s] of [['spanish', one.pdf], ['arabic', ar.pdf], ['booklet', (await b64(book))]]) fs.writeFileSync(path.join(here, 'test-out', `${n}.pdf`), Buffer.from(s, 'base64'));
await nx('trStart', 'c', longPdf, 'French', 'Worksheet', 1);
await nx('trStep', 'c');
await nx('trFail', 'c', 'Claude is offline');
const bad = await nx('trStep', 'c');
ok(!bad.running && bad.trouble === 'Claude is offline', 'a question that failed ends it with its reason');
await nx('trMore', 'c', 1);
ok(!!(await nx('trStep', 'c')).ask, 'and it asks again');
await nx('trStop', 'c');
ok((await nx('trStep', 'c')).running === false, 'Stop stops it');
ok(await nx('trStep', 'a').then(() => false, (e) => /closed/.test(e.message)), 'an old translation is closed');

await browser.close();
console.log(failed ? `${failed} failed` : 'all passed');
process.exit(failed ? 1 : 0);
