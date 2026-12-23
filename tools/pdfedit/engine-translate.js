// window.nxr (Resources/PdfEdit/pdfreading.js): the laptop's translation of a PDF in its own layout (nexus desktop/src/pdf/:
// blocks.ts finds the paragraphs, translator.ts asks for them, typeset.ts sets the answers in their places), with pdf.js to read
// the pages. Loaded by engine-reading.js when something is translated. The iPad asks Claude itself: `step` hands it the next
// question (or says it is over), `give` brings the answer back. One PDF at a time.
import * as pdfjs from 'pdfjs-dist';
import * as worker from 'pdfjs-worker';
import { Translator } from 'desktop/pdf/translator';
import { translatedPdf } from 'desktop/pdf/typeset';
import { loadPdf } from 'desktop/pdf/edit/pageedit';
import { PDFDocument } from 'pdf-lib';
export * from './engine-request.js';

// pdf.js without a worker of its own (a page opened from a file can't start one)
globalThis.pdfjsWorker = worker;
// it draws between two frames of the screen, and this page is hardly ever on it
globalThis.requestAnimationFrame = (f) => setTimeout(() => f(performance.now()), 0);
globalThis.cancelAnimationFrame = (n) => clearTimeout(n);

const bytes = (b64) => { const s = atob(b64); const out = new Uint8Array(s.length); for (let i = 0; i < s.length; i++) out[i] = s.charCodeAt(i); return out; };
const b64 = (u) => { let s = ''; for (let i = 0; i < u.length; i += 0x8000) s += String.fromCharCode.apply(null, u.subarray(i, i + 0x8000)); return btoa(s); };

let now = null; // { key, input, src, doc, tr, near, lang, name, ask, given, wake }

const job = (key) => { if (!now || now.key !== key) throw new Error('The translation was closed'); return now; };

/** a new translation of this PDF; `near` is the page he is on (from 1). It starts at once */
export async function start(key, pdf, lang, name, near) {
  await end();
  const input = bytes(pdf), doc = await pdfjs.getDocument({ data: input.slice(), isEvalSupported: false }).promise;
  const me = { key, input, doc, src: null, lang, name, near, ask: null, given: new Set(), wake: () => {} };
  me.tr = new Translator(lang, doc, (prompt, system) => new Promise((ok, no) => { me.ask = { prompt, system, ok, no, told: false }; me.wake(); }));
  me.tr.hear(() => me.wake());
  now = me;
  void me.tr.start(() => me.near);
  return { pages: doc.numPages };
}

/** waits for what comes next: a question for Claude ({ ask }), or the end ({ running: false }); with the pages read since last time */
export async function step(key) {
  const me = job(key);
  while (me === now && me.tr.running && !(me.ask && !me.ask.told)) await new Promise((r) => { me.wake = r; });
  me.wake = () => {};
  if (me !== now) return { running: false, fresh: [], pages: 0 };
  const fresh = [];
  for (let p = 1; p <= me.doc.numPages; p++) if (me.tr.pageRead(p) && !me.given.has(p)) { me.given.add(p); fresh.push(p); }
  const ask = me.ask && !me.ask.told ? { prompt: me.ask.prompt, system: me.ask.system } : null;
  if (ask) me.ask.told = true;
  return { running: me.tr.running, ask, fresh, pages: me.tr.pages, of: me.doc.numPages, missing: me.tr.missing, trouble: me.tr.trouble };
}
export function give(key, text, near) { const me = job(key), a = me.ask; me.near = near; me.ask = null; a?.ok({ text }); return {}; }
export function fail(key, why) { const me = job(key), a = me.ask; me.ask = null; a?.no(new Error(why)); return {}; }
export function stop(key) { job(key).tr.stop(); return {}; }
/** the rest of the pages, and what Claude gave no answer for, from the page he is on */
export function more(key, near) { const me = job(key); me.near = near; if (me.tr.missing) { me.given.clear(); void me.tr.again(() => me.near); } else void me.tr.run(() => me.near); return {}; }

/** page `p` (from 1) translated, as a PDF of that page alone, for the screen */
export async function page(key, p) {
  const me = job(key), { book, looks } = me.tr;
  me.src ??= await loadPdf(me.input);
  const of = me.src.getPage(p - 1), one = await PDFDocument.create();
  for (let i = 1; i < p; i++) one.addPage([10, 10]);
  const [q] = await one.copyPages(me.src, [p - 1]);
  one.addPage(q);
  // translatedPdf goes through every page: the ones before this are blank and have no words, so only this one is set
  let here = false;
  const only = { count: p, doc: book.doc, page: (n) => book.page(n), units: async (n) => { if (n === p) here = true; return here ? book.units(n) : []; } };
  const all = await PDFDocument.load(await translatedPdf(await one.save(), only, looks, me.lang, me.name, me.tr.answer, () => {}));
  const out = await PDFDocument.create(), [r] = await out.copyPages(all, [p - 1]);
  out.addPage(r);
  return { pdf: b64(await out.save()), w: of.getWidth(), h: of.getHeight() };
}
/** the whole PDF with everything translated so far in its place, to save */
export async function whole(key) { const me = job(key); return { pdf: b64(await translatedPdf(me.input, me.tr.book, me.tr.looks, me.lang, me.name, me.tr.answer, () => {})) }; }

export async function end() {
  const me = now;
  now = null;
  if (!me) return {};
  me.tr.stop(); me.wake();
  await me.doc.loadingTask.destroy().catch(() => {});
  return {};
}

/** a page's words, for test-reading.mjs */
globalThis.nxrWords = async (pdf, p) => {
  const d = await pdfjs.getDocument({ data: bytes(pdf), isEvalSupported: false }).promise;
  const t = await (await d.getPage(p)).getTextContent();
  return t.items.map((i) => i.str ?? '').join(' ');
};
