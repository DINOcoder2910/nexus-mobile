// window.nx: the laptop's Nexus PDF round 3 code (nexus desktop/src/pdf/edit/: pageedit.ts, content.ts, flow.ts, office.ts, pics.ts) for the
// iPad's Sources/Pdf/PdfEngine.swift, which runs it in one hidden web view. Every PDF, picture and Office file goes in and out as
// base64; each function answers a plain object. What is new here is only what the laptop gets from pdf.js or its window: the lines
// of words on a page (lines), a web page's own words (webHtml) and Make a PDF's joining of its parts (make, as Make.tsx's make()).
import {
  addPicture, background, crop, editPicture, editWords, flatten, headerFooter, looks, pagePictures, setBookmarks, setLabels, split, watermark,
  loadPdf, pageContent, stdFont,
} from 'desktop/pdf/edit/pageedit';
import { parse, readPage } from 'desktop/pdf/edit/content';
import { htmlToPdf, PAPER } from 'desktop/pdf/edit/flow';
import { excelToPdf, slidesToPdf, wordToPdf } from 'desktop/pdf/edit/office';
import { keepLayers } from 'desktop/pdf/layerpdf';
import { picBytes } from 'desktop/pdf/edit/pics';
import { Marked } from 'marked';
export * from './engine-scans.js';
import { degrees, PDFArray, PDFDict, PDFDocument, PDFName, PDFNumber, PDFStream, rgb } from 'pdf-lib';

const bytes = (b64) => { const s = atob(b64); const out = new Uint8Array(s.length); for (let i = 0; i < s.length; i++) out[i] = s.charCodeAt(i); return out; };
const b64 = (u) => { let s = ''; for (let i = 0; i < u.length; i += 0x8000) s += String.fromCharCode.apply(null, u.subarray(i, i + 0x8000)); return btoa(s); };
const N = (s) => PDFName.of(s);

// ------------------------------------------------------------------------------------------------ the lines of words on a page

/** the page's fonts as content.ts's reader needs them (pageedit.ts's fontReader, which it keeps to itself) and their BaseFont */
function fonts(doc, page) {
  page.node.normalize();
  const all = page.node.Resources()?.lookupMaybe(N('Font'), PDFDict);
  const measure = PDFDocument.create();
  return measure.then((m) => {
    const made = new Map();
    const std = (f) => { let x = made.get(f); if (!x) { x = m.embedStandardFont(f); made.set(f, x); } return x; };
    const base = (name) => all?.lookupMaybe(N(name), PDFDict)?.lookupMaybe(N('BaseFont'), PDFName)?.asString().slice(1) ?? '';
    const info = (name) => {
      const f = all?.lookupMaybe(N(name), PDFDict);
      if (!f) return { two: false, width: () => 500 };
      if (f.lookupMaybe(N('Subtype'), PDFName)?.asString() === '/Type0') {
        const d = f.lookupMaybe(N('DescendantFonts'), PDFArray)?.lookupMaybe(0, PDFDict);
        const dw = d?.lookupMaybe(N('DW'), PDFNumber)?.asNumber() ?? 1000;
        const w = new Map();
        const arr = d?.lookupMaybe(N('W'), PDFArray);
        if (arr) {
          const xs = arr.asArray().map((x) => d.context.lookup(x));
          for (let i = 0; i < xs.length;) {
            const a = xs[i], b = xs[i + 1];
            if (!(a instanceof PDFNumber)) break;
            if (b instanceof PDFArray) { b.asArray().forEach((v, k) => { const n = d.context.lookup(v); if (n instanceof PDFNumber) w.set(a.asNumber() + k, n.asNumber()); }); i += 2; }
            else { const c = xs[i + 2]; if (b instanceof PDFNumber && c instanceof PDFNumber) for (let k = a.asNumber(); k <= b.asNumber() && k - a.asNumber() < 70000; k++) w.set(k, c.asNumber()); i += 3; }
          }
        }
        return { two: true, width: (c) => w.get(c) ?? dw };
      }
      const first = f.lookupMaybe(N('FirstChar'), PDFNumber)?.asNumber() ?? 0;
      const widths = f.lookupMaybe(N('Widths'), PDFArray);
      const missing = f.lookupMaybe(N('FontDescriptor'), PDFDict)?.lookupMaybe(N('MissingWidth'), PDFNumber)?.asNumber();
      if (widths) {
        const ws = widths.asArray().map((x) => { const n = f.context.lookup(x); return n instanceof PDFNumber ? n.asNumber() : 0; });
        return { two: false, width: (c) => ws[c - first] ?? missing ?? 500 };
      }
      const bf = base(name);
      if (/symbol|dingbat/i.test(bf)) return { two: false, width: () => missing ?? 600 };
      const lk = looks(bf);
      const font = std(stdFont(lk.family, lk.bold, lk.italic));
      return { two: false, width: (c) => { try { return font.widthOfTextAtSize(String.fromCharCode(c < 32 ? 32 : c), 1000); } catch { return 500; } } };
    };
    return { info, base };
  });
}

/**
 * The page's words as lines Edit can change: runs of words that follow on along one line (one after the other in the drawing, each
 * starting near where the one before ended, at one size) joined. Each line: where it starts on its baseline, its direction, length,
 * height and size (what pageedit.ts's editWords takes), its box, and its font's look. The words themselves come from PDFKit.
 */
export async function lines(pdf, page) {
  const doc = await loadPdf(bytes(pdf));
  const pg = doc.getPage(page);
  const f = await fonts(doc, pg);
  const xo = pg.node.Resources()?.lookupMaybe(N('XObject'), PDFDict);
  const isImage = (n) => { const s = xo?.lookup(N(n)); return s instanceof PDFStream && s.dict.lookupMaybe(N('Subtype'), PDFName)?.asString() === '/Image'; };
  const { runs } = readPage(parse(pageContent(doc, pg)), f.info, isImage);
  const out = [];
  let cur = null;
  for (const r of runs) {
    if (!r.codes.length) continue;
    const dx = r.end[0] - r.at[0], dy = r.end[1] - r.at[1];
    const len = Math.hypot(dx, dy);
    // the size as drawn on the page (the font size times the matrices' scale)
    const size = Math.hypot(r.trm[2], r.trm[3]) || r.size;
    const dir = len > 1e-3 ? [dx / len, dy / len] : [r.trm[0] / (Math.hypot(r.trm[0], r.trm[1]) || 1), r.trm[1] / (Math.hypot(r.trm[0], r.trm[1]) || 1)];
    if (cur) {
      const ox = r.at[0] - cur.end[0], oy = r.at[1] - cur.end[1];
      const along = ox * cur.dir[0] + oy * cur.dir[1], across = -ox * cur.dir[1] + oy * cur.dir[0];
      if (Math.abs(across) < cur.size * 0.3 && along > -cur.size * 0.5 && along < cur.size * 1.2 && Math.abs(size - cur.size) < cur.size * 0.2) {
        cur.end = r.end;
        cur.box = [Math.min(cur.box[0], r.box[0]), Math.min(cur.box[1], r.box[1]), Math.max(cur.box[2], r.box[2]), Math.max(cur.box[3], r.box[3])];
        continue;
      }
    }
    cur = { at: r.at, end: r.end, dir, size, box: r.box, font: f.base(r.font) };
    out.push(cur);
  }
  return out
    .map((l) => {
      const width = Math.hypot(l.end[0] - l.at[0], l.end[1] - l.at[1]);
      const lk = looks(l.font);
      return { at: l.at, dir: l.dir, width, height: l.size, size: l.size, box: l.box, family: lk.family, bold: lk.bold, italic: lk.italic, font: l.font };
    })
    .filter((l) => l.width > 0.5);
}

// ------------------------------------------------------------------------------------------------ the edits (pageedit.ts as it is)

const pic = (p) => (p ? { bytes: bytes(p.data), png: !!p.png } : undefined);
const done = async (u) => ({ pdf: b64(await u) });

export const pictures = async (pdf, page) => pagePictures(bytes(pdf), page);
export async function words(pdf, e) {
  let input = bytes(pdf);
  if (e.cover) {
    // written over (the iPad asks when a change in place left the old words showing): the page's white over the old line,
    // as editWords does when it can't find the words in the drawing, then the words as new ones
    const doc = await PDFDocument.load(input);
    const l = Math.hypot(e.dir[0], e.dir[1]) || 1, ux = e.dir[0] / l, uy = e.dir[1] / l;
    const d = e.height * 0.25;
    doc.getPage(e.page).drawRectangle({
      x: e.at[0] - ux + uy * d, y: e.at[1] - uy - ux * d, width: e.width + 2, height: e.height * 1.3,
      rotate: degrees((Math.atan2(uy, ux) * 180) / Math.PI), color: rgb(1, 1, 1),
    });
    input = await doc.save();
    e = { ...e, fresh: true };
  }
  const r = await editWords(input, e);
  return { pdf: b64(r.bytes), covered: r.covered || !!e.cover, lost: r.lost };
}
export const picture = (pdf, page, n, ch) =>
  done(editPicture(bytes(pdf), page, n, ch.kind === 'swap' ? { kind: 'swap', img: bytes(ch.data), png: !!ch.png } : ch));
export const putPicture = (pdf, page, img, png, box) => done(addPicture(bytes(pdf), page, bytes(img), png, box));
export const header = (pdf, h) => done(headerFooter(bytes(pdf), h));
export const mark = (pdf, w) => done(watermark(bytes(pdf), { ...w, img: pic(w.img) }));
export const back = (pdf, b) => done(background(bytes(pdf), { ...b, img: pic(b.img) }));
export const cropTo = (pdf, boxes) => done(crop(bytes(pdf), new Map(boxes.map((b) => [b.page, b.box]))));
export const labels = (pdf, ranges) => done(setLabels(bytes(pdf), ranges));
export const bookmarks = (pdf, list) => done(setBookmarks(bytes(pdf), list));
export async function parts(pdf, by) { return { parts: (await split(bytes(pdf), by)).map(b64) }; }
export async function flat(pdf, what) { const r = await flatten(bytes(pdf), what); return { pdf: b64(r.bytes), count: r.count }; }

// ------------------------------------------------------------------------------------------------ Make a PDF

async function markdownPdf(md, title, paper) {
  const html = await new Marked({ gfm: true, breaks: true }).parse(md);
  return htmlToPdf(html, { paper, title });
}

/** a web page's own words (its article or main part, without its menus), as Make.tsx's fetchPage keeps them */
export function webHtml(html, url) {
  const d = new DOMParser().parseFromString(html, 'text/html');
  const main = d.querySelector('article') ?? d.querySelector('main') ?? d.body;
  main.querySelectorAll('nav, header nav, footer, aside, script, style, noscript, form, iframe, [role=navigation], [aria-hidden=true]').forEach((x) => x.remove());
  main.querySelectorAll('img').forEach((im) => { try { im.setAttribute('src', new URL(im.getAttribute('src') ?? '', url).href); } catch { im.remove(); } });
  main.querySelectorAll('a[href]').forEach((a) => { try { a.setAttribute('href', new URL(a.getAttribute('href') ?? '', url).href); } catch { /* left */ } });
  const title = d.title || url;
  return { title, html: `<h1>${title.replace(/</g, '&lt;')}</h1><p><a href="${url}">${url}</a></p>${main.innerHTML}` };
}

/** one part of the new PDF as its own PDF (a picture is put in by make itself) */
async function partOf(it, paper) {
  const title = it.title || 'Untitled';
  switch (it.kind) {
    case 'pdf': return bytes(it.data);
    case 'docx': return wordToPdf(bytes(it.data), title, paper);
    case 'xlsx': return excelToPdf(bytes(it.data), title, paper);
    case 'pptx': return slidesToPdf(bytes(it.data), title);
    case 'html': return htmlToPdf(it.text, { paper, title });
    case 'md': return markdownPdf(it.text, title, paper);
    default: throw new Error(`${title} isn’t a kind of file Nexus can make a PDF from`);
  }
}

/** Make a PDF: the parts in the order listed, pictures a page each (fitted to the paper, or a page the picture's size) */
export async function make(items, o) {
  const layered = [];
  const out = await PDFDocument.create();
  out.setTitle(o.name || 'New PDF');
  out.setProducer('Nexus PDF');
  const [pw, ph] = PAPER[o.paper] ?? PAPER.a4;
  for (const it of items) {
    if (it.kind === 'picture') {
      const p = await picBytes(new Blob([bytes(it.data)]));
      const img = p.png ? await out.embedPng(p.bytes) : await out.embedJpg(p.bytes);
      if (o.fit === 'picture') { const w = p.w * 0.75, h = p.h * 0.75; out.addPage([w, h]).drawImage(img, { x: 0, y: 0, width: w, height: h }); continue; }
      const side = p.w > p.h;
      const W = side ? ph : pw, H = side ? pw : ph, m = 24;
      const s = Math.min((W - 2 * m) / p.w, (H - 2 * m) / p.h);
      out.addPage([W, H]).drawImage(img, { x: (W - p.w * s) / 2, y: (H - p.h * s) / 2, width: p.w * s, height: p.h * s });
      continue;
    }
    let part;
    try { const b = await partOf(it, o.paper); part = await PDFDocument.load(b, { ignoreEncryption: true }); if (part.catalog.has(N('OCProperties'))) layered.push(new Uint8Array(b)); } catch (e) { throw new Error(`${it.title || 'A part'}: ${e.message}`); }
    for (const p of await out.copyPages(part, part.getPageIndices())) out.addPage(p);
  }
  // (pages copied leave their PDF's list of layers behind, and hidden ones would show)
  const all = await out.save();
  return { pdf: b64(layered.length ? await keepLayers(all, layered) : all), pages: out.getPageCount() };
}

/** a picture as the bytes a PDF can hold (PNG or JPEG, turned upright) */
export async function pictureBytes(data) { const p = await picBytes(new Blob([bytes(data)])); return { data: b64(p.bytes), png: p.png, w: p.w, h: p.h }; }

// ------------------------------------------------------------------------------------------------ reading and sheets (mind map, layers, booklet, translation)

export * from './engine-reading.js';
