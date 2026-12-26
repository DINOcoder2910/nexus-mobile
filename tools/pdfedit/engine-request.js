// window.nxr's Send for others to sign (nexus desktop/src/pdf/request.ts and requestpdf.ts): whose turn, the emails' words, what his
// mail says, the boxes in the copy that goes out, what is in a copy that comes back, the finished PDF and its record. Part of
// pdfreading.js, as it needs pdf.js. Requests come in as the JSON text of a row (NexusCore PdfRequest). It only works things out:
// nothing here can reach his mail (build.mjs leaves the laptop's window and its calls out of request.ts).
import * as pdfjs from 'pdfjs-dist';
import { allSigned, emailFor, finalEmail, holders, readMail } from 'desktop/pdf/request';
import { drawPage, finish, lookAt, openSignFields, withBoxes } from 'desktop/pdf/requestpdf';
import { hasSignature } from 'desktop/pdf/signed';

const bytes = (b64) => { const s = atob(b64); const out = new Uint8Array(s.length); for (let i = 0; i < s.length; i++) out[i] = s.charCodeAt(i); return out; };
const b64 = (u) => { let s = ''; for (let i = 0; i < u.length; i += 0x8000) s += String.fromCharCode.apply(null, u.subarray(i, i + 0x8000)); return btoa(s); };

/** the signature fields the PDF has already, still empty, and whether it is signed with a digital ID */
export async function rqFields(pdf) {
  const u = bytes(pdf), doc = await pdfjs.getDocument({ data: u.slice(), verbosity: 0, isEvalSupported: false }).promise;
  try { return { own: await openSignFields(doc), signed: hasSignature(u) }; } finally { void doc.loadingTask.destroy(); }
}
/** the copy that goes out, and the people with each box's field */
export async function rqBoxes(pdf, req) {
  const r = await withBoxes(bytes(pdf), JSON.parse(req));
  return { pdf: b64(r.bytes), people: JSON.stringify(r.people) };
}
/** who has to sign now, and whether everyone has */
export const rqTurn = (req) => { const r = JSON.parse(req); return { ids: holders(r).map((p) => p.id), all: allSigned(r) }; };
/** the emails to these people (`final`: the one to everyone), for the composer */
export function rqEmails(req, ids, kind) {
  const r = JSON.parse(req);
  return { list: kind === 'final' ? [finalEmail(r)] : ids.map((id) => emailFor(r, r.people.find((p) => p.id === id), kind)) };
}
/** what these conversations (his mail's answers, as JSON text) say about one person: { say } the changed details, or null */
export function rqMail(req, id, threads) {
  const r = JSON.parse(req), say = readMail(r, r.people.find((p) => p.id === id), threads.map((t) => JSON.parse(t)));
  return { say: say ? JSON.stringify(say) : null };
}
/** what is in the copy that came back; `sent` null: nothing to compare it with */
export async function rqLook(req, id, got, sent) {
  const r = JSON.parse(req), person = r.people.find((p) => p.id === id);
  const l = await lookAt({ pdfjs, sent: sent ? bytes(sent) : null, got: bytes(got), person, all: r.people.flatMap((p) => p.boxes ?? []), draw: drawPage });
  return { verdict: l.verdict, head: l.head, loose: l.loose, lines: l.lines, seen: l.boxes.map((b) => b.seen) };
}
/** the finished PDF and the record beside it, when it can't hold it; `files`: each PDF the request names, by its path */
export async function rqFinish(req, files) {
  const read = async (p) => { if (!files[p]) throw new Error(`${p.split(/[\\/]/).pop()} isn’t on this device`); return bytes(files[p]); };
  const f = await finish(JSON.parse(req), pdfjs, read);
  return { final: f.final && b64(f.final), record: f.record && b64(f.record) };
}
