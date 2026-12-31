// The page's own half of Import from OneNote (built into Resources/Tools/onenote.html by build.mjs): what the laptop's worker
// (nexus desktop/src/onenote/worker.ts) does around the importer, here with the app at the other end. The app starts one job in a
// fresh page with nxOneNote.start(job); every file is read and written by the app (the backend's onenote* commands).
//   page -> app:  { what: 'io', cmd, args }  answered with the command's answer; all of it JSON text
//                 { what: 'progress' | 'done' | 'error', data }
import wasm from 'onenote/reader.wasm';
import { makeReader } from 'onenote/reader.js';
import { treeOf, stripExt } from 'onenote/source.js';
import { runImport, scanTree } from 'onenote/importer.js';

const post = (m) => window.webkit.messageHandlers.nexus.postMessage(JSON.stringify(m));
const call = async (cmd, args) => JSON.parse(await post({ what: 'io', cmd, args }));
const tell = (what, data) => { post({ what, data }).catch(() => {}); };

const b64 = (u) => { let s = ''; for (let i = 0; i < u.length; i += 0x8000) s += String.fromCharCode(...u.subarray(i, i + 0x8000)); return btoa(s); };
const unb64 = (s) => { const b = atob(s), u = new Uint8Array(b.length); for (let i = 0; i < b.length; i++) u[i] = b.charCodeAt(i); return u; };

let reader;
const getReader = () => (reader ??= makeReader(wasm));
const tree = (o, r) => treeOf(o.files.map((path) => ({ path, read: async () => unb64((await call('onenoteRead', { path })).data) })), stripExt(o.name), r);

// the writes go in batches (a board's tiles, texts and pictures together); a look or a new folder sends what is waiting first
let batch = [], size = 0;
async function flush() { if (!batch.length) return; const files = batch; batch = []; size = 0; await call('onenoteWrite', { files }); }
const io = {
  exists: async (path) => { await flush(); return call('onenoteExists', { path }); },
  mkdir: async (path) => { await flush(); await call('onenoteMkdir', { path }); },
  write: async (path, d) => {
    if (typeof d === 'string') { batch.push({ path, text: d }); size += d.length; } else { batch.push({ path, data: b64(d) }); size += d.length * 1.4; }
    if (size > 6e6 || batch.length > 400) await flush();
  },
};

// job: { t: 'scan' | 'run', open: onenoteOpen's answer, name }
export function start(job) {
  (async () => {
    const r = getReader(), onProgress = (p) => tell('progress', p);
    if (job.t === 'scan') return { ...await scanTree(await tree(job.open, r), r, onProgress), one: job.open.one };
    const out = await runImport(await tree(job.open, r), r, io, { dest: 'notebooks', name: job.name, asNotebook: job.open.one, onProgress });
    await flush();
    return out;
  })().then((out) => tell('done', out), (e) => tell('error', String((e && e.message) || e)));
  return true;
}
