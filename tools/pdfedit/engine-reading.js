// window.nx, the reading and sheets half (Dec 24 2026): the laptop's mind map (maptree.ts), layers (layerpdf.ts), booklet and poster
// (impose.ts), and the translation beside the original, whose code (engine-translate.js, with pdf.js) is a file of its own,
// Resources/PdfEdit/pdfreading.js, loaded the first time something is translated. engine.js exports all of this with its own.
import { MAP_SCHEMA, MAP_SYSTEM, mapPrompt, readMap } from 'desktop/pdf/maptree';
import { flattenLayers, idOf, keepLayers, layersOf, startLayers } from 'desktop/pdf/layerpdf';
import { bookletPdf, PAPERS, posterPdf, posterPlan } from 'desktop/pdf/impose';
import { frame, loadPdf } from 'desktop/pdf/edit/pageedit';
import { PDFArray, PDFDict, PDFName, PDFRef } from 'pdf-lib';

const bytes = (b64) => { const s = atob(b64); const out = new Uint8Array(s.length); for (let i = 0; i < s.length; i++) out[i] = s.charCodeAt(i); return out; };
const b64 = (u) => { let s = ''; for (let i = 0; i < u.length; i += 0x8000) s += String.fromCharCode.apply(null, u.subarray(i, i + 0x8000)); return btoa(s); };
const N = (s) => PDFName.of(s);

// ------------------------------------------------------------------------------------------------ mind map

/** as Reading.tsx's marked(): each page with its number, cut at so many letters */
const MOST = 160000;
function marked(name, pages) {
  let s = '', to = 0;
  for (const [i, t] of pages.entries()) {
    const add = `\n[Page ${i + 1}]\n${t}\n`;
    if (s.length + add.length > MOST) break;
    s += add; to = i + 1;
  }
  return { text: `<pdf name="${name}">${s}</pdf>`, to };
}
/** what Claude is asked (the laptop's words; the shape goes in the prompt, as the iPad's client takes no schema), and how many pages it reads */
export function mapAsk(name, pages) {
  const m = marked(name, pages);
  return { system: MAP_SYSTEM, prompt: `${mapPrompt(m.text)}\n\nReply with JSON only, no other words, in this schema:\n${JSON.stringify(MAP_SCHEMA)}`, read: m.to };
}
/** the map in Claude's answer, or { map: null } */
export const mapRead = (text, name, pages, read) => ({ map: readMap(null, text, name, pages, read) });

// ------------------------------------------------------------------------------------------------ layers

/** the layers as the PDF lists them, and the ids of those that start hidden */
export async function layers(pdf) {
  const u = bytes(pdf), rows = await layersOf(u);
  if (!rows.length) return { rows, hidden: [] };
  const oc = (await loadPdf(u)).catalog.lookupMaybe(N('OCProperties'), PDFDict), D = oc?.lookupMaybe(N('D'), PDFDict);
  const list = (d, k) => (d?.lookupMaybe(N(k), PDFArray)?.asArray() ?? []).filter((r) => r instanceof PDFRef);
  const on = new Set(list(D, 'ON').map(String)), off = new Set(list(D, 'OFF').map(String)), base = D?.lookup(N('BaseState')) === N('OFF');
  return { rows, hidden: list(oc, 'OCGs').filter((r) => off.has(String(r)) || (base && !on.has(String(r)))).map(idOf) };
}
const shows = (hidden) => { const h = new Set(hidden); return (id) => !h.has(id); };
export const layersStart = async (pdf, hidden) => ({ pdf: b64(await startLayers(bytes(pdf), shows(hidden))) });
// (a hidden layer that isn't in these bytes is refused: what is on it would be kept)
export const layersFlat = async (pdf, hidden) => ({ pdf: b64(await flattenLayers(bytes(pdf), shows(hidden), hidden)) });
/** a PDF made of other PDFs' pages gets their list of layers back; the same bytes when there is nothing to put back */
export const layersKeep = async (pdf, from) => ({ pdf: b64(await keepLayers(bytes(pdf), from.map(bytes))) });

// ------------------------------------------------------------------------------------------------ booklet and poster

const paper = (id) => (PAPERS.find((p) => p.id === id) ?? PAPERS[0]).size;
export const papers = () => PAPERS.map((p) => ({ id: p.id, label: p.label, w: p.size[0], h: p.size[1] }));
/** `sides`: [{ sheet, back, left, right }] in the order printed (NexusCore PdfBooklet), a blank as -1 */
export async function booklet(pdf, pages, sides, size) {
  const at = (n) => (typeof n === 'number' && n >= 0 ? n : null);
  return { pdf: b64(await bookletPdf(bytes(pdf), pages, sides.map((s) => ({ sheet: s.sheet, back: !!s.back, pages: [at(s.left), at(s.right)] })), paper(size))) };
}
export async function poster(pdf, index, across, size, way) {
  const u = bytes(pdf), f = frame((await loadPdf(u)).getPage(index));
  const plan = posterPlan(f.W, f.H, across, paper(size), way === 'auto' ? f.W > f.H : way === 'landscape');
  return { pdf: b64(await posterPdf(u, index, plan)), cols: plan.cols, rows: plan.rows };
}

// ------------------------------------------------------------------------------------------------ translation beside the original

let more = null;
/** engine-translate.js, loaded when it is first needed */
function translating() {
  more ??= new Promise((ok, no) => {
    const s = document.createElement('script');
    s.src = 'pdfreading.js';
    s.onload = () => ok(window.nxr);
    s.onerror = () => { more = null; no(new Error('The part of Nexus that translates a PDF is missing')); };
    document.head.appendChild(s);
  });
  return more;
}
const over = (fn) => async (...a) => (await translating())[fn](...a);
export const trStart = over('start');
export const trStep = over('step');
export const trGive = over('give');
export const trFail = over('fail');
export const trStop = over('stop');
export const trMore = over('more');
export const trPage = over('page');
export const trWhole = over('whole');
export const trEnd = over('end');
// Send for others to sign (engine-request.js), in the same file as it needs pdf.js too
export const rqFields = over('rqFields');
export const rqBoxes = over('rqBoxes');
export const rqTurn = over('rqTurn');
export const rqEmails = over('rqEmails');
export const rqMail = over('rqMail');
export const rqLook = over('rqLook');
export const rqFinish = over('rqFinish');
