// The laptop's rich-text block editor on the iPad (nexus docs/rich-text.md "Editors": the same editor in a web view). A block's words are
// edited as its doc in a ProseMirror view with the laptop's own commands, keys and typing rules (board/richedit.js), Review mode and a
// locked draft (board/richreview.js), and the words as markdown going back to the app on every change (the copy's words, which the board,
// drafts, comments, sync and search keep using, as the laptop's item._md). Sources/Writing/RichEditor.swift hosts it and talks to it
// through window.rich (in) and webkit.messageHandlers.rich (out). Built by tools/richtext/build.mjs from a nexus checkout.
//
// Places in the words cross the bridge as offsets in that markdown (UTF-16, as NSString counts), mapped to and from the doc with the
// laptop's board/richanchor.js, so the app's comments, flashcards, tasks and Review buttons work on the same ranges as before.
import { EditorView, Decoration, DecorationSet } from 'prosemirror-view';
import { Plugin, PluginKey, TextSelection, AllSelection } from 'prosemirror-state';
import { undo, redo, undoDepth, redoDepth, closeHistory } from 'prosemirror-history';
import katex from 'katex';
import { Slice } from 'prosemirror-model';
import { schema } from 'nexus/board/richschema.js';
import * as R from 'nexus/board/richedit.js';
import { docToMd } from 'nexus/board/richmd.js';
import { docForMd } from 'nexus/board/richblock.js';
import { readDoc, FIRST_TAB, tabIds } from 'nexus/board/richfile.js';
import { blockTransform } from 'nexus/board/livetext.js';
import { richMap, toMd, toDoc, posAt } from 'nexus/board/richanchor.js';
import { reviewPlugin, lockPlugin, REVIEW } from 'nexus/board/richreview.js';
import { richCount } from 'nexus/board/richwords.js';
import { accentDead, ACCENT_KEYS } from 'nexus/board/blocks.js';
import { richKit } from 'nexus/board/richkit.js';
import { localToday } from 'nexus/board/richslash.js';
import { cards } from 'nexus/board/richday.js';

const post = (m) => { try { window.webkit.messageHandlers.rich.postMessage(m); } catch { if (window.richOut) window.richOut(m); } };
const mdOf = (doc) => { const md = docToMd(doc.header, doc.docs).replace(/\n$/, ''); return opts.line || opts.chat ? lightLine(md) : md; };
// a field of one line (the laptop's parts/RichText/RichEdit.tsx, oneLine): words that start with "- " or "1." are no list, and the markdown
// keeps no backslash it can do without ("about $5"), since what it stores is also read as plain words
const LEAD = '\u2060';
function docFor(md, prev) {
  if (!opts.line) return docForMd(md, prev);
  const read = (s) => { const d = docForMd(s, null), t = tabOf(d); return { d, t, node: d.docs[t] || schema.nodes.doc.create(null, [schema.nodes.paragraph.create()]) }; };
  let r = read(md && !md.includes('\n') ? LEAD + md : md);
  const first = r.node.firstChild && r.node.firstChild.firstChild;
  if (first && first.isText && first.text.startsWith(LEAD)) r.node = r.node.replace(1, 2, Slice.empty);
  else if (md && !md.includes('\n')) r = read(md);
  return { header: r.d.header, docs: { ...r.d.docs, [r.t]: R.oneLine(r.node) } };
}
function lightLine(md) {
  if (!md.includes('\\')) return md;
  const light = md.replace(/\\([^\w\s])/g, '$1'), d = docFor(light, null);
  return docToMd(d.header, d.docs).replace(/\n$/, '') === md ? light : md;
}
// the laptop's text kit (nexus docs/rich-text.md "One text part"): the / and @ menu, tables, chips. No bar over selected words:
// the app's own format bar does that. Links and Maps open in Safari or Maps through the app ({ t: 'open' }); /place asks
// OpenStreetMap (Photon, the laptop's Where search) and still takes a typed name when that can't be reached.
const placeFind = async (q) => {
  try {
    const r = await fetch('https://photon.komoot.io/api/?limit=6&q=' + encodeURIComponent(q));
    const j = await r.json();
    const found = (j.features || []).map((f) => f.properties || {}).filter((p) => p.name).map((p) => {
      const rest = [p.street && (p.housenumber ? p.housenumber + ' ' : '') + p.street, p.city, p.country].filter(Boolean).filter((x) => x !== p.name);
      return { name: p.name, label: [p.name, ...rest].join(', ') };
    });
    return { mine: [], found };
  } catch { return null; }
};
window.richRoom = 100000; // menus open below the caret, never squeezed into the block's own height (tellSize grows the view)
new MutationObserver(() => tellSize()).observe(document.body, { childList: true });
// /task and /capture open the app's own capture box (its lights, chips and field buttons) with the words so far: { t: 'taskAsk', id,
// words, kind } to the app, rich.taskAnswer(id, { ref, label } | null) back when the box closes. A task's chip opens the task.
const asks = new Map(); let askNo = 0;
const taskAsk = (words, kind) => new Promise((done) => { for (const d of asks.values()) d(null); asks.clear(); asks.set(++askNo, done); post({ t: 'taskAsk', id: askNo, words, kind }); });
// cards (Sources/Writing/RichEditor+Cards.swift): the app has the Brain's list, the page asks it. A chip draws its own words until its
// title comes (rich.cardTitles: null, the card is gone); @ shows what the last answer has until its own comes (rich.cardHits).
const titles = new Map(), untold = new Set();
cards.title = (ref) => {
  if (!titles.has(ref) && !untold.has(ref)) {
    if (!untold.size) queueMicrotask(() => { post({ t: 'cardTitles', refs: [...untold] }); untold.clear(); });
    untold.add(ref);
  }
  return titles.get(ref);
};
const plainLow = (s) => s.normalize('NFD').replace(/\p{M}/gu, '').toLowerCase().trim();
let hits = { q: null, rows: [], at: 0 }, hitsFor = null, hitsAgain = null;
const cardFind = (q, again) => {
  if (hits.q === q && Date.now() - hits.at < 2000) return hits.rows;
  hitsAgain = again;
  if (hitsFor !== q) { hitsFor = q; post({ t: 'cardFind', q }); }
  return hits.rows.filter((h) => plainLow(h.label).includes(plainLow(q)));
};
const cardNew = (title) => {
  const id = [...crypto.getRandomValues(new Uint8Array(5))].map((b) => b.toString(16).padStart(2, '0')).join('');
  titles.set(id, title);
  post({ t: 'cardNew', id, title });
  return { ref: id, label: title };
};
const cardPicked = (ref) => { hits.q = null; post({ t: 'cardPicked', ref }); };
// a hold on a card's chip: a look at the card, and the tap that ends it opens nothing
let heldChip = 0;
{
  let wait = 0, from = null;
  const drop = () => { clearTimeout(wait); from = null; };
  document.addEventListener('touchstart', (e) => {
    drop();
    const chip = e.target.closest && e.target.closest('.rt-chip-card');
    if (!chip || e.touches.length > 1) return;
    from = { x: e.touches[0].clientX, y: e.touches[0].clientY };
    wait = setTimeout(() => {
      heldChip = Date.now();
      const r = chip.getClientRects()[0] || chip.getBoundingClientRect();
      post({ t: 'cardLook', ref: chip.dataset.ref, x: r.left, y: r.top, w: r.width, h: r.height });
    }, 450);
  }, { passive: true, capture: true });
  document.addEventListener('touchmove', (e) => { const t = e.touches[0]; if (from && t && Math.hypot(t.clientX - from.x, t.clientY - from.y) > 8) drop(); }, { passive: true, capture: true });
  for (const end of ['touchend', 'touchcancel']) document.addEventListener(end, () => { if (heldChip) heldChip = Date.now(); drop(); }, { passive: true, capture: true });
}
const open = (kind, ref) => {
  if (kind === 'card') { if (Date.now() - heldChip > 700) post({ t: 'cardOpen', ref }); heldChip = 0; return true; }
  if (kind === 'date' && /^\d{4}-\d{2}-\d{2}/.test(ref)) { post({ t: 'open', day: ref.slice(0, 10) }); return true; }
  if (kind !== 'task') return false;
  post({ t: 'open', task: ref }); return true;
};
const hooks = { cardFind, cardNew, cardPicked, today: () => localToday(), open, taskAsk, openUrl: (url) => post({ t: 'open', url }), placeFind, copy: (text) => navigator.clipboard?.writeText(text) };
const blockKit = richKit({ hooks, bubble: false }), lineKit = richKit({ hooks, bubble: false, line: true });
// Claude's box (the laptop's claude/Panel.tsx): blocks as they are typed, no / or @ menu, since / is Claude's own command there
const chatKit = richKit({ hooks, bubble: false, slash: false });

const tabOf = (doc) => tabIds(doc.header)[0] || FIRST_TAB;
const host = () => document.getElementById('ed');

let view = null;
let held = null; // { doc: { header, docs }, md }: the block's doc and the markdown the app holds for it (the same words)
let tab = FIRST_TAB;
let opts = { chem: true, review: false, locked: false, line: false, chat: false };
let marked = []; // comment ranges, as markdown offsets [from, to]
let spanish = []; // Spanish underlines (Sources/Writing/BoardSpanish.swift): [from, to, kind] in markdown offsets, kind error | accent
let mapCache = null; // richMap of `held`, made when a place has to cross the bridge

// ---------------------------------------------------------------------------------------------------- places: markdown <-> doc
function map() {
  if (!mapCache || mapCache.md !== held.md || mapCache.node !== view.state.doc) mapCache = { md: held.md, node: view.state.doc, m: richMap({ header: held.doc.header, docs: { ...held.doc.docs, [tab]: view.state.doc } }, tab, held.md) };
  return mapCache.m;
}
const docRange = (from, to) => { const r = toDoc(map(), from, to); return r ? { from: Math.max(0, Math.min(r.from, view.state.doc.content.size)), to: Math.max(0, Math.min(r.to, view.state.doc.content.size)) } : null; };
function selMd() {
  const { from, to } = view.state.selection;
  try { const r = toMd(map(), from, to); if (r) return { loc: r.from, len: Math.max(0, r.to - r.from) }; } catch {}
  return { loc: held.md.length, len: 0 };
}
function posFromMd(o, bias = 1) { try { return Math.max(0, Math.min(posAt(map(), o, bias), view.state.doc.content.size)); } catch { return view.state.doc.content.size; } }

// ---------------------------------------------------------------------------------------------------- the look
// look: { size, scale, family, color, muted, accent, rule, codeBack, fill, dark, padX, padY, fullscreen, page: { top, right, bottom, left },
// styles: { title|h1|h2|h3|body|quote|code: { size, weight, color, line, before, after, indent } }, hl: { name: css }, colors: { name: css } }
const FAMILY = { sans: '-apple-system, system-ui, sans-serif', serif: 'ui-serif, Georgia, serif', mono: 'ui-monospace, Menlo, monospace', rounded: 'ui-rounded, -apple-system, sans-serif' };
function setLook(L) {
  if (!L) return;
  const s = L.scale || 1, root = document.documentElement, css = [];
  root.classList.toggle('full', !!L.fullscreen);
  window.richRoom = L.fullscreen ? 0 : 100000; // the Writing view is a real page: its menus stay inside it and flip up at the foot
  root.classList.toggle('dark', !!L.dark);
  root.style.setProperty('--ink', L.color || '#1b1b1b');
  root.style.setProperty('--muted', L.muted || '#6b6b6b');
  root.style.setProperty('--accent', L.accent || '#1f5fd1');
  root.style.setProperty('--rule', L.rule || 'rgba(0,0,0,.15)');
  root.style.setProperty('--code-back', L.codeBack || 'rgba(0,0,0,.05)');
  root.style.setProperty('--family', FAMILY[L.family] || FAMILY.sans);
  root.style.setProperty('--size', (L.size || 17) * s + 'px');
  root.style.setProperty('--list', (L.size || 17) * 1.4 * s + 'px');
  const pad = L.fullscreen ? L.page || { top: 56, right: 72, bottom: 280, left: 72 } : { top: (L.padY || 0) * s, right: (L.padX || 0) * s, bottom: (L.padY || 0) * s, left: (L.padX || 0) * s };
  root.style.setProperty('--pad', `${pad.top}px ${pad.right}px ${pad.bottom}px ${pad.left}px`);
  // the marks' places as the closed block draws them (MDLayoutManager): measured from the words' top, in ems of the line
  const m = L.marks || {}, em = (v) => (+v || 0).toFixed(4) + 'em';
  root.style.setProperty('--quote', (m.quote || Math.round((L.size || 17) * 1.125)) * s + 'px');
  root.style.setProperty('--dot-x', em(Math.max(0.16, (m.dash || 0.36) / 2) - 0.16));
  root.style.setProperty('--dot-y', em((m.ascent || 0.95) - (m.xHeight || 0.52) / 2 - 0.16));
  root.style.setProperty('--box-x', em(Math.max(0, ((m.brackets || 0.8) - 0.9) / 2)));
  root.style.setProperty('--box-y', em((m.ascent || 0.95) - (m.capHeight || 0.7) / 2 - 0.45));
  const st = L.styles || {};
  // every paragraph its style's space after (the copy is one line a paragraph; BlockStyler adds the same); `shift` lifts the words to
  // the top of their line as TextKit has them, and the last line ends with its words (TextKit gives it no line spacing)
  const rule = (sel, v) => { if (v) css.push(`${sel}{font-size:${v.size * s}px;font-weight:${v.weight};color:${v.color};line-height:${v.line};margin:${(v.before || 0) * s}px 0 ${(v.after || 0) * s}px ${(v.indent || 0) * s}px;position:relative;top:${-(v.shift || 0) * s}px}`); };
  rule('#ed .ProseMirror > p, #ed .rt-body', st.body);
  rule('#ed .rt-title', st.title); rule('#ed .rt-h1', st.h1); rule('#ed .rt-h2', st.h2); rule('#ed .rt-h3', st.h3);
  rule('#ed .rt-quote', st.quote); rule('#ed .rt-code', st.code);
  css.push('#ed .ProseMirror > :first-child{margin-top:0}#ed .ProseMirror > :last-child{margin-bottom:0}');
  for (const id of ['body', 'title', 'h1', 'h2', 'h3', 'quote']) if (st[id]) css.push(`#ed .ProseMirror > .rt-${id}:last-child{margin-bottom:${-2 * (st[id].shift || 0) * s}px}`);
  // a run of quote lines: one bar down the run (the space between them is padding, inside the bar); the bar stops at the last line's words
  if (st.quote) css.push(`#ed .rt-quote{--qcut:${2 * (st.quote.shift || 0) * s}px}#ed .rt-quote:has(+ .rt-quote){--qcut:0px;margin-bottom:0;padding-bottom:${(st.quote.after || 0) * s}px}`);
  for (const [k, v] of Object.entries(L.hl || {})) css.push(`#ed mark[data-c="${k}"]{background:${v}}`);
  for (const [k, v] of Object.entries(L.colors || {})) css.push(`#ed .rt-color[data-c="${k}"]{color:${v}}`);
  document.getElementById('look').textContent = css.join('\n');
  if (view) sizeSoon();
}

// ---------------------------------------------------------------------------------------------------- what the editor shows besides the words
// list numbers and checkboxes (the laptop's app/boardrich.js listDeco); a checkbox is ticked by a tap
const listDeco = new Plugin({
  props: {
    decorations(state) {
      const labels = R.listLabels(state.doc), out = [];
      state.doc.forEach((n, off, i) => {
        if (labels[i]) out.push(Decoration.node(off, off + n.nodeSize, { 'data-n': labels[i] }));
        if (n.type.name === 'paragraph' && n.attrs.list === 'check') out.push(Decoration.widget(off + 1, () => { const cb = document.createElement('span'); cb.className = 'rt-box' + (n.attrs.checked ? ' on' : ''); cb.dataset.pos = String(off); cb.contentEditable = 'false'; return cb; }, { side: -1, key: 'cb' + off + (n.attrs.checked ? 'x' : '') }));
      });
      return DecorationSet.create(state.doc, out);
    },
    handleDOMEvents: {
      mousedown(v, e) { const cb = e.target.closest && e.target.closest('.rt-box[data-pos]'); if (!cb) return false; e.preventDefault(); return true; },
      touchend(v, e) {
        const cb = e.target.closest && e.target.closest('.rt-box[data-pos]'); if (!cb) return false;
        e.preventDefault(); if (!opts.locked) R.toggleCheckAt(+cb.dataset.pos)(v.state, v.dispatch); return true;
      },
      click(v, e) {
        const cb = e.target.closest && e.target.closest('.rt-box[data-pos]'); if (!cb) return false;
        e.preventDefault(); if (!opts.locked) R.toggleCheckAt(+cb.dataset.pos)(v.state, v.dispatch); return true;
      },
    },
  },
});
// the words open comments sit on, lit as on the board
const MARKED = new PluginKey('marked');
const markedPlugin = new Plugin({
  key: MARKED,
  state: { init: () => 0, apply: (tr, v) => (tr.getMeta(MARKED) ? v + 1 : v) },
  props: {
    decorations(state) {
      if (!marked.length || !held) return null;
      const out = [];
      for (const [a, b] of marked) { const r = docRange(a, b); if (r && r.to > r.from) out.push(Decoration.inline(r.from, r.to, { class: 'rt-marked' })); }
      return DecorationSet.create(state.doc, out);
    },
  },
});
// a Spanish block's mistakes, underlined as on the laptop (desktop/src/board/spanish.ts); a tap on one asks the app for its fix
const SPANISH = new PluginKey('spanish');
const spanishPlugin = new Plugin({
  key: SPANISH,
  state: { init: () => 0, apply: (tr, v) => (tr.getMeta(SPANISH) ? v + 1 : v) },
  props: {
    decorations(state) {
      if (!spanish.length || !held || !view) return null; // (while the view is being made: the open's first dispatch draws them)
      const out = [];
      for (const [a, b, kind] of spanish) { const r = docRange(a, b); if (r && r.to > r.from) out.push(Decoration.inline(r.from, r.to, { class: 'rt-es' + (kind === 'accent' ? ' rt-es-accent' : ''), 'data-es': String(a) })); }
      return DecorationSet.create(state.doc, out);
    },
    handleDOMEvents: {
      touchend(v, e) {
        const el = e.target.closest && e.target.closest('.rt-es[data-es]'); if (!el) return false;
        const r = el.getBoundingClientRect();
        post({ t: 'es', at: +el.dataset.es, x: r.left, y: r.top, w: r.width, h: r.height });
        return false;
      },
    },
  },
});
// maths typeset in place
const typeset = (el, display) => { try { el.innerHTML = katex.renderToString(el.dataset.tex || '', { displayMode: display, throwOnError: false, strict: 'ignore' }); } catch { el.textContent = el.dataset.tex || ''; } };
class MathView {
  constructor(node) { const d = node.type.name === 'math'; this.dom = document.createElement(d ? 'div' : 'span'); this.dom.className = d ? 'rt-math' : 'rt-mathin'; this.dom.dataset.tex = node.attrs.tex; typeset(this.dom, d); }
  stopEvent() { return false; }
  ignoreMutation() { return true; }
}

// the iPad's keys in a block (Sources/Writing/BlockEditor.swift's, the laptop's board keys): styles, Word's accent keys, and the ones the app
// handles (Esc, the Writing view, find, a link)
const STYLES = { '1': 'h1', '2': 'h2', '3': 'h3', '0': 'body' };
let dead = null;
const keys = new Plugin({
  props: {
    handleKeyDown(v, e) {
      const typeIn = (ch) => { e.preventDefault(); v.dispatch(v.state.tr.insertText(ch).scrollIntoView()); return true; };
      if (e.metaKey && e.altKey && e.shiftKey && (e.key === '?' || e.key === '/' || e.code === 'Slash')) { dead = null; return typeIn('¿'); }
      if (e.metaKey && e.altKey && e.shiftKey && (e.key === '!' || e.key === '1' || e.code === 'Digit1')) { dead = null; return typeIn('¡'); }
      const d = accentDead(e); if (d) { e.preventDefault(); dead = d; return true; }
      if (dead && !['Shift', 'Control', 'Alt', 'Meta'].includes(e.key)) { const ch = ACCENT_KEYS[dead][e.key]; dead = null; if (ch && !e.ctrlKey && !e.altKey && !e.metaKey) return typeIn(ch); }
      const mod = e.metaKey || e.ctrlKey;
      // Return in a one-line field is the app's submit (a menu that is open took it before this)
      if (opts.line && e.key === 'Enter') { if (e.isComposing) return false; e.preventDefault(); if (!document.querySelector('.rts')) post({ t: 'submit' }); return true; }
      if (e.key === 'Escape') { e.preventDefault(); post({ t: 'key', name: 'done' }); return true; }
      if (mod && e.key === 'Enter') { e.preventDefault(); post({ t: 'key', name: 'writing' }); return true; }
      if (mod && !e.shiftKey && (e.key === 'f' || e.key === 'F')) { e.preventDefault(); post({ t: 'key', name: 'find' }); return true; }
      if (mod && !e.shiftKey && (e.key === 'k' || e.key === 'K')) { e.preventDefault(); post({ t: 'key', name: 'link' }); return true; }
      if (opts.line) return false; // no headings or quotes in a line
      if (mod && e.shiftKey && (e.key === '!' || e.code === 'Digit1')) { e.preventDefault(); return R.setStyle('title')(v.state, v.dispatch); }
      if (mod && e.shiftKey && (e.key === '>' || e.key === '.' || e.code === 'Period')) { e.preventDefault(); return R.setStyle('quote')(v.state, v.dispatch); }
      if (mod && !e.shiftKey && !e.altKey && STYLES[e.key]) { e.preventDefault(); return R.setStyle(STYLES[e.key])(v.state, v.dispatch); }
      return false;
    },
    handleDOMEvents: {
      // the system's own Bold / Italic / Underline (the edit menu's Format, ⌘B when the app doesn't take it): the doc's marks, not the page's
      beforeinput(v, e) {
        const mark = { formatBold: 'b', formatItalic: 'i', formatUnderline: 'u', formatStrikeThrough: 's' }[e.inputType];
        if (!mark) return false;
        e.preventDefault(); R.toggleMark(mark)(v.state, v.dispatch); return true;
      },
    },
  },
});

// ---------------------------------------------------------------------------------------------------- telling the app
let stateT = 0, sizeT = 0;
function stateSoon() { if (!stateT) stateT = requestAnimationFrame(() => { stateT = 0; tellState(); }); }
function sizeSoon() { if (!sizeT) sizeT = requestAnimationFrame(() => { sizeT = 0; tellSize(); }); }
function tellState() {
  if (!view) return;
  const st = view.state, M = (n) => R.markActive(st, n);
  const node = st.doc, c = richCount(node);
  let caret = null;
  try { const r = view.coordsAtPos(st.selection.head); caret = { x: r.left + window.scrollX, y: r.top + window.scrollY, h: r.bottom - r.top }; } catch {}
  const hl = R.markAttrs(st, 'hl'), col = R.markAttrs(st, 'color'), link = R.markAttrs(st, 'link');
  post({
    t: 'state', style: R.styleAt(st), list: R.listAt(st),
    marks: { b: M('b'), i: M('i'), u: M('u'), s: M('s'), code: M('code'), sup: M('sup'), sub: M('sub') },
    hl: hl ? hl.c : null, color: col ? col.c : null, link: link ? link.href : null,
    canUndo: undoDepth(st) > 0, canRedo: redoDepth(st) > 0, sel: selMd(), empty: st.selection.empty, words: c.words, chars: c.chars, caret,
  });
}
function tellSize() {
  if (!view) return;
  const e = host();
  // an open menu (/ menu, a table's menus, its filters) sits below the words: the view grows to show it whole
  const menus = [...document.querySelectorAll('.rtm, .rts, .rtt-filters')].map((m) => m.getBoundingClientRect().bottom + 8);
  const menu = Math.ceil(Math.max(0, ...menus));
  post({ t: 'size', w: Math.ceil(e.scrollWidth), h: Math.ceil(Math.max(e.getBoundingClientRect().height, menu)), menu });
}

// ---------------------------------------------------------------------------------------------------- the editor
function dispatchTransaction(tr) {
  const remote = !!tr.getMeta('remote');
  view.updateState(view.state.apply(tr));
  if (tr.docChanged) {
    const doc = { header: held.doc.header, docs: { ...held.doc.docs, [tab]: view.state.doc } };
    if (remote) held = { doc, md: held.md }; // (the app set the words: it holds them as it sent them)
    else { held = { doc, md: mdOf(doc) }; post({ t: 'change', md: held.md }); }
    sizeSoon();
  }
  stateSoon();
}

window.rich = {
  // open: { md (the block's words as the app holds them), jsonl (its .jsonl as last read or written, for ids), look, chem, review, locked,
  // lang, caret: 'start' | 'end' | 'all' | { loc, len } (markdown offsets) | { x, y } (a point in the page), marked: [[from, to]],
  // spanish: [[from, to, kind]], focus, line (a field of one line: Return posts { t: 'submit' }, no blocks), hint (the Return key's word:
  // send, done, go), chat (Claude's box: no menus, light markdown) }
  open(o) {
    if (view) { view.destroy(); view = null; }
    let prev = null;
    if (o.jsonl) try { const d = readDoc(o.jsonl); prev = { doc: d, md: mdOf(d) }; } catch {}
    const md = String(o.md == null ? '' : o.md);
    opts = { chem: o.chem !== false, review: !!o.review, locked: !!o.locked, line: !!o.line, chat: !!o.chat };
    document.documentElement.classList.toggle('tall', opts.chat); // scrolls once it is as tall as the app lets it be
    const doc = docFor(md, prev), kit = opts.line ? lineKit : opts.chat ? chatKit : blockKit;
    held = { doc, md }; tab = tabOf(doc); mapCache = null;
    marked = o.marked || [];
    spanish = o.spanish || [];
    setLook(o.look);
    const node = doc.docs[tab] || schema.nodes.doc.create(null, [schema.nodes.paragraph.create()]);
    const state = R.richState(node, { line: opts.line, chem: () => opts.chem, plugins: [...kit.plugins, keys, listDeco, markedPlugin, spanishPlugin, reviewPlugin(() => opts.review), lockPlugin(() => opts.locked)] });
    const ed = host(); ed.textContent = '';
    view = new EditorView(ed, {
      state, dispatchTransaction,
      nodeViews: { ...kit.nodeViews, math: (n) => new MathView(n), mathin: (n) => new MathView(n) },
      attributes: { spellcheck: 'true', autocapitalize: 'sentences', autocorrect: 'on', ...(opts.line ? { 'aria-multiline': 'false' } : {}), ...(o.hint ? { enterkeyhint: o.hint } : {}) },
    });
    if (o.lang) view.dom.lang = o.lang;
    // typing starts and ends (a text box outside a board, RichTextField.swift, saves when it ends)
    view.dom.addEventListener('focus', () => post({ t: 'focus', on: true }));
    view.dom.addEventListener('blur', () => post({ t: 'focus', on: false }));
    const st = view.state;
    let sel = TextSelection.atEnd(st.doc);
    if (o.caret === 'start') sel = TextSelection.atStart(st.doc);
    else if (o.caret === 'all') sel = new AllSelection(st.doc);
    else if (o.caret && o.caret.loc != null) { const a = posFromMd(o.caret.loc), b = posFromMd(o.caret.loc + (o.caret.len || 0), -1); sel = TextSelection.between(st.doc.resolve(Math.min(a, b)), st.doc.resolve(Math.max(a, b))); }
    else if (o.caret && o.caret.x != null) { const p = view.posAtCoords({ left: o.caret.x, top: o.caret.y }); if (p) sel = TextSelection.near(st.doc.resolve(p.pos)); }
    view.dispatch(st.tr.setSelection(sel).setMeta('addToHistory', false));
    if (o.focus !== false) view.focus();
    tellSize(); tellState();
    return true;
  },
  close() { if (view) { view.dom.blur(); view.destroy(); view = null; } held = null; titles.clear(); hits.q = hitsFor = hitsAgain = null; return true; },
  // Return on an attached keyboard in Claude's box (the app's key command): asked through the page, so letters still on their way are in
  submit() { if (view && !view.composing) post({ t: 'submit' }); return true; },
  focus() { if (view) view.focus(); return true; },
  blur() { if (view) view.dom.blur(); return true; },
  setLook(L) { setLook(L); return true; },
  setOpts(o) { Object.assign(opts, o || {}); if (o && o.lang != null && view) view.dom.lang = o.lang || ''; if (view) view.dispatch(view.state.tr.setMeta(MARKED, true)); return true; },
  setMarked(list) { marked = list || []; if (view) view.dispatch(view.state.tr.setMeta(MARKED, true)); return true; },
  setSpanish(list) { spanish = list || []; if (view) view.dispatch(view.state.tr.setMeta(SPANISH, true).setMeta('addToHistory', false)); return true; },
  // the app's own edit of the words (a Review button, Spanish's Correct, a task chip...): `md` with the selection at { loc, len }, one undo step
  setMd(md, loc, len) {
    if (!view) return false;
    md = String(md);
    const next = docFor(md, held);
    const t = blockTransform(view.state.doc, next.docs[tab] || next.docs[tabOf(next)]);
    const tr = view.state.tr; for (const s of t.steps) tr.step(s);
    tr.setMeta(REVIEW, true); // (already as Review mode writes it; and it goes through a locked draft's filter like Review's own)
    held = { doc: { header: next.header, docs: { ...held.doc.docs, [tab]: tr.doc } }, md };
    mapCache = null;
    if (loc != null) { const a = posFromMdIn(tr.doc, next, md, loc), b = posFromMdIn(tr.doc, next, md, loc + (len || 0), -1); try { tr.setSelection(TextSelection.between(tr.doc.resolve(Math.min(a, b)), tr.doc.resolve(Math.max(a, b)))); } catch {} }
    view.dispatch(closeHistory(tr.scrollIntoView()));
    return true;
  },
  // the other device's words merged in (the app merged them): the doc made to say `md`, ids kept, the caret staying where they didn't
  // change anything; not an undo step
  remote(md) {
    if (!view) return false;
    md = String(md);
    const next = docFor(md, held);
    const t = blockTransform(view.state.doc, next.docs[tab] || next.docs[tabOf(next)]);
    held = { doc: { header: next.header, docs: { ...held.doc.docs, [tab]: view.state.doc } }, md };
    mapCache = null;
    if (!t.steps.length) { stateSoon(); return true; }
    const tr = view.state.tr; for (const s of t.steps) tr.step(s);
    view.dispatch(tr.setMeta('addToHistory', false).setMeta('remote', true));
    return true;
  },
  taskAnswer(id, got) { const d = asks.get(id); asks.delete(id); if (d) d(got || null); return !!d; },
  // the task was taken back (Undo): its chip is his words again
  cardTitles(now) {
    for (const [ref, t] of Object.entries(now)) titles.set(ref, t);
    for (const el of document.querySelectorAll('.rt-chip-card')) {
      const ref = el.dataset.ref; if (!(ref in now)) continue;
      el.classList.toggle('gone', now[ref] === null);
      if (now[ref] && el.textContent !== now[ref]) el.textContent = now[ref];
    }
    return true;
  },
  cardHits(q, rows) {
    if (q !== hitsFor) return false;
    hits = { q, rows, at: Date.now() }; hitsFor = null;
    const again = hitsAgain; hitsAgain = null; if (again) again();
    return true;
  },
  untask(ref, words, kind = 'task') {
    if (!view) return false;
    const at = []; view.state.doc.descendants((n, pos) => { if (n.type === schema.nodes.chip && n.attrs.kind === kind && n.attrs.ref === ref) at.push(pos); });
    if (!at.length) return false;
    const tr = view.state.tr; for (const pos of at.reverse()) { if (words) tr.replaceWith(pos, pos + 1, schema.text(words)); else tr.delete(pos, pos + 1); }
    view.dispatch(tr);
    return true;
  },
  select(loc, len) {
    if (!view) return false;
    const a = posFromMd(loc), b = posFromMd(loc + (len || 0), -1);
    view.dispatch(view.state.tr.setSelection(TextSelection.between(view.state.doc.resolve(Math.min(a, b)), view.state.doc.resolve(Math.max(a, b)))).scrollIntoView());
    view.focus();
    return true;
  },
  // the bar's and the keys' actions -> whether it did something
  cmd(name, arg) {
    if (!view) return false;
    const run = (c) => { const ok = c(view.state, view.dispatch); view.focus(); return !!ok; };
    switch (name) {
      case 'bold': return run(R.toggleMark('b'));
      case 'italic': return run(R.toggleMark('i'));
      case 'underline': return run(R.toggleMark('u'));
      case 'strike': return run(R.toggleMark('s'));
      case 'code': return run(R.toggleMark('code'));
      case 'sup': return run(R.toggleMark('sup'));
      case 'sub': return run(R.toggleMark('sub'));
      case 'highlight': return run(R.highlight(arg || 'yellow'));
      case 'color': return run(R.textColor(arg || null));
      case 'bullets': return run(R.toggleList('bullet'));
      case 'numbers': return run(R.toggleList('number'));
      case 'checklist': return run(R.toggleList('check'));
      case 'style': return run(R.setStyle(arg));
      case 'title': case 'h1': case 'h2': case 'h3': case 'body': case 'quote': return run(R.setStyle(name));
      case 'codeblock': return run(R.setStyle('code'));
      case 'indent': return run(R.indent(1));
      case 'outdent': return run(R.indent(-1));
      case 'align': return run(R.setAlign(arg || 'left'));
      case 'link': return run(R.setLink(arg || null));
      case 'dead': dead = ACCENT_KEYS[arg] ? arg : null; view.focus(); return true; // a native accent key (the app's key list took it first)
      case 'undo': return run(undo);
      case 'redo': return run(redo);
      case 'divider': { view.dispatch(view.state.tr.replaceSelectionWith(schema.nodes.divider.create()).scrollIntoView()); view.focus(); return true; }
      case 'insert': { if (!arg) return false; view.dispatch(view.state.tr.insertText(String(arg)).scrollIntoView()); view.focus(); return true; }
      // a link typed in: arg { text, href } at the caret (the bar's Link with nothing selected)
      case 'insertLink': {
        if (!arg || !arg.href) return false;
        const t = String(arg.text || arg.href), { from } = view.state.selection;
        const tr = view.state.tr.insertText(t); tr.addMark(from, from + t.length, schema.marks.link.create({ href: String(arg.href) })).removeStoredMark(schema.marks.link);
        view.dispatch(tr.scrollIntoView()); view.focus(); return true;
      }
      case 'selectAll': { view.dispatch(view.state.tr.setSelection(new AllSelection(view.state.doc))); view.focus(); return true; }
      default: return false;
    }
  },
  // the selection's words as plain text
  selected() { if (!view) return ''; const { from, to } = view.state.selection; return view.state.doc.textBetween(from, to, '\n', ' '); },
  // rectangles of markdown ranges in the page (for the Writing view's comment cards and going to a comment): [{ x, y, w, h } | null]
  rects(list) {
    if (!view) return [];
    return (list || []).map(([a, b]) => {
      const r = docRange(a, b); if (!r) return null;
      try { const s = view.coordsAtPos(r.from), e = view.coordsAtPos(Math.max(r.from, r.to), -1); return { x: s.left + window.scrollX, y: s.top + window.scrollY, w: Math.max(1, e.right - s.left), h: Math.max(e.bottom, s.bottom) - s.top }; } catch { return null; }
    });
  },
  state() { tellState(); return true; },
};
// a markdown offset as a place in a doc that isn't the editor's yet (setMd's)
function posFromMdIn(node, doc, md, o, bias = 1) {
  try { return Math.max(0, Math.min(posAt(richMap({ header: doc.header, docs: { ...doc.docs, [tab]: node } }, tab, md), o, bias), node.content.size)); } catch { return node.content.size; }
}

new ResizeObserver(() => sizeSoon()).observe(document.getElementById('ed'));
// a menu opening, filling with what it found, or closing changes no words: the view grows and shrinks with it all the same
new MutationObserver((list) => { if (list.some((m) => m.target === document.body || m.target.closest?.('.rtm, .rts, .rtt-filters'))) sizeSoon(); }).observe(document.body, { childList: true, subtree: true });
document.addEventListener('selectionchange', () => stateSoon());
post({ t: 'loaded' });
