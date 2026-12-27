// window.nx, the scans, the archive copy and digital IDs (Dec 23 2026): the laptop's clean.ts, pdfa.ts and digital.ts run as they are
// for the iPad's Sources/Pdf/PdfScans.swift, PdfArchive.swift and PdfDigital.swift. What the laptop gets from pdf.js, a page drawn to
// pixels with its words, comes from PDFKit here: `ask({ what: 'draw' … })` goes to PdfEngine.swift, which answers a JPEG.
// A long scan crosses in pieces and stays here while it is worked on (hold…), so there is never a second whole copy of it as text, and
// one page at a time is drawn.
import { cleanPdf, cleanPixels, scanPages, scanPicture } from 'desktop/pdf/clean';
import { CantArchive, toPdfA } from 'desktop/pdf/pdfa';
import { checkSignatures, makeId, openId, signPdf } from 'desktop/pdf/digital';
import { Rev } from 'desktop/pdf/rev';
import { PDFDict, PDFNumber, PDFRef } from 'pdf-lib';
import sans from 'pdfjs-dist/standard_fonts/LiberationSans-Regular.ttf';
import sansBold from 'pdfjs-dist/standard_fonts/LiberationSans-Bold.ttf';
import sansItalic from 'pdfjs-dist/standard_fonts/LiberationSans-Italic.ttf';
import sansBoldItalic from 'pdfjs-dist/standard_fonts/LiberationSans-BoldItalic.ttf';
import serif from 'pdfjs-dist/standard_fonts/FoxitSerif.pfb';
import serifBold from 'pdfjs-dist/standard_fonts/FoxitSerifBold.pfb';
import serifItalic from 'pdfjs-dist/standard_fonts/FoxitSerifItalic.pfb';
import serifBoldItalic from 'pdfjs-dist/standard_fonts/FoxitSerifBoldItalic.pfb';
import fixed from 'pdfjs-dist/standard_fonts/FoxitFixed.pfb';
import fixedBold from 'pdfjs-dist/standard_fonts/FoxitFixedBold.pfb';
import fixedItalic from 'pdfjs-dist/standard_fonts/FoxitFixedItalic.pfb';
import fixedBoldItalic from 'pdfjs-dist/standard_fonts/FoxitFixedBoldItalic.pfb';
import symbol from 'pdfjs-dist/standard_fonts/FoxitSymbol.pfb';
import dingbats from 'pdfjs-dist/standard_fonts/FoxitDingbats.pfb';
import printInks from 'pdfjs-dist/iccs/CGATS001Compat-v2-micro.icc';

const FONTS = {
  'LiberationSans-Regular.ttf': sans, 'LiberationSans-Bold.ttf': sansBold, 'LiberationSans-Italic.ttf': sansItalic, 'LiberationSans-BoldItalic.ttf': sansBoldItalic,
  'FoxitSerif.pfb': serif, 'FoxitSerifBold.pfb': serifBold, 'FoxitSerifItalic.pfb': serifItalic, 'FoxitSerifBoldItalic.pfb': serifBoldItalic,
  'FoxitFixed.pfb': fixed, 'FoxitFixedBold.pfb': fixedBold, 'FoxitFixedItalic.pfb': fixedItalic, 'FoxitFixedBoldItalic.pfb': fixedBoldItalic,
  'FoxitSymbol.pfb': symbol, 'FoxitDingbats.pfb': dingbats,
};

const bytes = (b64) => { const s = atob(b64); const out = new Uint8Array(s.length); for (let i = 0; i < s.length; i++) out[i] = s.charCodeAt(i); return out; };
const b64 = (u) => { let s = ''; for (let i = 0; i < u.length; i += 0x8000) s += String.fromCharCode.apply(null, u.subarray(i, i + 0x8000)); return btoa(s); };

/** PdfEngine.swift answers these (a test puts its own `nexusAsk` on the window) */
const ask = (m) => (window.webkit?.messageHandlers?.nexus ? window.webkit.messageHandlers.nexus.postMessage(m) : window.nexusAsk(m));
const note = (text, done = 0, of = 0) => { void Promise.resolve(ask({ what: 'note', text, done, of })).catch(() => {}); };

/** can this page sign? (WebCrypto needs a secure context) */
export function secure() { return { ok: !!(window.isSecureContext && window.crypto?.subtle) }; }

// ------------------------------------------------------------------------------------------------ pixels

/** a canvas given back at once: a phone keeps few big ones */
const free = (c) => { c.width = 0; c.height = 0; };

async function pixOf(data) {
  const url = URL.createObjectURL(new Blob([bytes(data)], { type: 'image/jpeg' })), img = new Image();
  try { img.src = url; await img.decode(); } catch { throw new Error('The page couldn’t be drawn'); } finally { URL.revokeObjectURL(url); }
  const c = document.createElement('canvas');
  c.width = img.naturalWidth; c.height = img.naturalHeight;
  const g = c.getContext('2d', { willReadFrequently: true });
  g.drawImage(img, 0, 0);
  const pix = g.getImageData(0, 0, c.width, c.height);
  free(c);
  return pix;
}

async function jpegOf(p, quality) {
  const c = document.createElement('canvas');
  c.width = p.width; c.height = p.height;
  c.getContext('2d').putImageData(new ImageData(p.data, p.width, p.height), 0, 0);
  const b = await new Promise((r) => c.toBlob(r, 'image/jpeg', quality));
  free(c);
  if (!b) throw new Error('The page is too big to draw');
  return new Uint8Array(await b.arrayBuffer());
}

/** the first page of a PDF drawn by PDFKit; `words`: its lines of words and where they are, as parts of the page from its top left */
async function draw(pdf, scale, marks) {
  const r = await ask({ what: 'draw', pdf: b64(pdf), scale, marks });
  if (!r?.jpeg) throw new Error('The page couldn’t be drawn');
  return { pix: await pixOf(r.jpeg), words: r.words ?? [] };
}
const drawScan = async (pdf, scale) => (await draw(pdf, scale, false)).pix;

// ------------------------------------------------------------------------------------------------ the PDF held here, in pieces

let coming = [], held = null, made = null, before = null;
const PIECE = 3 * 1024 * 1024;

export function hold(data, first) { if (first) { coming = []; held = null; made = null; before = null; } coming.push(bytes(data)); return {}; }
export function holdDone() {
  const all = new Uint8Array(coming.reduce((n, p) => n + p.length, 0));
  let at = 0;
  for (const p of coming) { all.set(p, at); at += p.length; }
  coming = []; held = all;
  return { size: all.length };
}
/** what a job made, a piece at a time; empty at its end */
export function madePart(at) { return { data: made && at < made.length ? b64(made.subarray(at, at + PIECE)) : '' }; }
export function letGo() { coming = []; held = null; made = null; before = null; return {}; }
/** (WebKit may have ended this page and started a new one: Swift hands the PDF over again when it reads these words) */
const need = () => { if (!held) throw new Error('nothing is held'); return held; };

// ------------------------------------------------------------------------------------------------ straighten and clean

export async function scans() { return { pages: await scanPages(need()) }; }

/** the page before, as the preview shows it */
export async function cleanBefore(index, dpi) {
  before = await scanPicture(need(), index, dpi, { draw: drawScan });
  return { jpeg: b64(await jpegOf(before, 0.85)) };
}
export async function cleanAfter(dpi, o) {
  if (!before) throw new Error('nothing is held');
  const r = await cleanPixels({ data: before.data.slice(), width: before.width, height: before.height }, dpi, o);
  return { jpeg: b64(await jpegOf(r.pix, 0.85)), angle: r.angle, specks: r.specks };
}

/** the scans on `pages` cleaned; the new PDF waits here for madePart. `window.nxStop`: stop after the page it is on */
export async function clean(pages, o, reread) {
  window.nxStop = false;
  before = null; made = null;
  const { bytes: out, ...r } = await cleanPdf(need(), pages, o, reread, {
    draw: drawScan, jpeg: jpegOf, stopped: () => !!window.nxStop,
    note: (p, k, of) => note(of > 1 ? `Cleaning page ${p + 1} (${k + 1} of ${of})…` : `Cleaning page ${p + 1}…`, k, of),
  });
  made = out;
  if (out) held = null;
  return { ...r, made: !!out };
}

// ------------------------------------------------------------------------------------------------ the archive copy

/** the PDF held, as PDF/A-2b (waiting for madePart), and what had to be done to it; `no`: why it can't be one */
export async function archive() {
  made = null;
  try {
    const r = await toPdfA(need(), {
      font: async (name) => { if (!FONTS[name]) throw new Error('A font that comes with Nexus is missing'); return bytes(FONTS[name]); },
      cmyk: async () => bytes(printInks),
      draw: (pdf, scale) => draw(pdf, scale, true), jpeg: jpegOf, note: (s) => note(s),
    });
    made = r.bytes;
    return { pictures: r.pictures, out: r.out, fonts: r.fonts };
  } catch (e) { if (e instanceof CantArchive) return { no: e.message }; throw e; }
}

// ------------------------------------------------------------------------------------------------ digital IDs and signatures

const about = (id) => ({ name: id.name, email: id.email, org: id.org, issuer: id.issuer, self: id.self, from: id.from.toISOString(), to: id.to.toISOString() });

export async function idMake(o) { const p12 = await makeId(o); return { data: b64(p12), about: about(await openId(p12, o.password)) }; }
export async function idOpen(data, password) { return { about: about(await openId(bytes(data), password)) }; }

/** the signature fields of the form: each one's page, box and whether it is signed */
export function signFields(pdf) {
  let r;
  try { r = new Rev(bytes(pdf)); return { fields: fieldsOf(r) }; } catch { return { fields: [] }; }
}
function fieldsOf(r) {
  const pages = r.pages(), out = [];
  for (const f of r.fields()) {
    if (f.kind !== 'Sig') continue;
    const box = f.boxes[0] ?? f.ref, d = box && r.of(box);
    if (!(d instanceof PDFDict)) continue;
    const rect = r.list(d, 'Rect').map((x) => { const n = r.of(x); return n instanceof PDFNumber ? n.asNumber() : 0; });
    const page = pages.findIndex((p) => r.list(p.dict, 'Annots').some((a) => a instanceof PDFRef && a.objectNumber === box.objectNumber));
    out.push({ name: f.name, page, rect: rect.length === 4 ? rect : [0, 0, 0, 0], signed: r.get(f.dict, 'V') instanceof PDFDict });
  }
  return out;
}

/** the PDF with the signature added after it. `at.fieldAt`: { page, rect } of an empty signature field as PDFKit has it. A signature
 * Nexus itself wouldn't accept is never handed over. */
export async function sign(pdf, id, password, o) {
  const from = bytes(pdf), { fieldAt, picture, ...rest } = o;
  let field = rest.field;
  if (fieldAt) {
    const off = (f) => f.rect.reduce((n, v, k) => n + Math.abs(v - fieldAt.rect[k]), 0);
    const near = fieldsOf(new Rev(from)).filter((f) => f.page === fieldAt.page && !f.signed).sort((a, b) => off(a) - off(b))[0];
    if (!near || off(near) > 8) throw new Error('That signature field isn’t in the PDF any more');
    field = near.name;
  }
  const out = await signPdf(from, { ...rest, ...(field ? { field } : {}), ...(picture ? { picture: bytes(picture) } : {}), id: await openId(bytes(id), password), when: new Date() });
  const mine = (await checkSignatures(out)).filter((x) => x.whole);
  if (mine.length !== 1 || mine[0].status !== 'good') throw new Error(`The signature didn’t come out right, so nothing was changed${mine[0] ? `: ${mine[0].why}` : ''}`);
  return { pdf: b64(out) };
}

/** every signature in the PDF, checked (digital.ts Sign), its days as ISO words */
export async function signatures(pdf) { return { signs: await checkSignatures(bytes(pdf)) }; }
