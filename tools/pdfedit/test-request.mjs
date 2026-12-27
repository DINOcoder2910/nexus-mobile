// Checks Send for others to sign (engine-request.js, in Resources/PdfEdit/pdfreading.js) in Chromium, as the iPad's web view runs it:
// the boxes in the copy that goes out, whose turn it is, the emails' words, what his mail says, what is in a copy that comes back,
// everyone's copies in one with the record; and that no file of the feature has a word of Mail's sending in it.
// Run after build.mjs:  node test-request.mjs
import { createRequire } from 'node:module';
import { PDFDocument, rgb, StandardFonts } from 'pdf-lib';
import fs from 'node:fs';
import path from 'node:path';

const here = path.dirname(new URL(import.meta.url).pathname);
const root = path.resolve(here, '..', '..');
const req = createRequire(import.meta.url);
const { chromium } = (() => { try { return req('playwright'); } catch { return req(path.join(process.env.NODE_PATH || '/opt/node22/lib/node_modules', 'playwright')); } })();
let failed = 0;
const ok = (c, what, saw) => { if (c) console.log('ok  ', what); else { failed++; console.log('FAIL', what, saw === undefined ? '' : JSON.stringify(saw).slice(0, 600)); } };
const b64 = async (d) => Buffer.from(await d.save({ useObjectStreams: false })).toString('base64');
const read = (s) => PDFDocument.load(Buffer.from(s, 'base64'));

// ---- nothing here can send
const files = [...fs.readdirSync(path.join(root, 'Sources', 'Pdf')).filter((f) => /^PdfRequest/.test(f)).map((f) => path.join(root, 'Sources', 'Pdf', f)),
  path.join(root, 'Packages', 'NexusCore', 'Sources', 'NexusCore', 'PdfRequest.swift'), path.join(here, 'engine-request.js')];
ok(files.length >= 5, 'the feature\'s files are found', files);
for (const f of files) {
  const s = fs.readFileSync(f, 'utf8'), bad = s.match(/mailSend|mailSendNow|mailSaveDraft|mailDraft|MFMail|smtp|mailto:/gi);
  ok(!bad, `${path.basename(f)} never sends`, bad);
  const calls = [...s.matchAll(/\bmail\w*\.call\(\s*([^,)]+)/gi)].map((m) => m[1]);
  ok(calls.every((c) => ['"mailPerson"', '"mailThread"', '"mailAttachment"', '"mailContacts"'].includes(c)), `${path.basename(f)} only reads mail`, calls);
}

const browser = await chromium.launch();
const tab = await browser.newPage();
tab.on('pageerror', (e) => ok(false, `page error: ${e.message}`));
await tab.goto('file://' + path.join(root, 'Resources', 'PdfEdit', 'pdfedit.html'));
await tab.waitForFunction(() => window.nxReady === true);
const nx = (fn, ...args) => tab.evaluate(([f, a]) => window.nx[f](...a), [fn, args]);
const fails = (fn, ...args) => nx(fn, ...args).then(() => null, (e) => e.message);

const lease = async (first = 'The rent is 900 a month') => {
  const d = await PDFDocument.create(), f = await d.embedFont(StandardFonts.Helvetica);
  for (const t of [first, 'Page two of the lease']) {
    const p = d.addPage([595, 842]);
    p.drawText(`${t}, and both sides agree to it.`, { x: 56, y: 760, size: 14, font: f });
    p.drawText('Signed by the tenant and by the owner of the house below.', { x: 56, y: 730, size: 14, font: f });
  }
  return d;
};
const box = (kind, page, rect) => ({ kind, page, rect, field: '' });
const people = [
  { id: 'p1', name: 'Asha Rao', email: 'asha@example.com', role: 'sign', state: 'waiting', boxes: [box('sign', 0, [56, 300, 236, 340]), box('date', 0, [260, 300, 356, 320])] },
  { id: 'p2', name: 'Daniel Kim', email: 'daniel@example.com', role: 'sign', state: 'waiting', boxes: [box('sign', 1, [56, 300, 236, 340])] },
  { id: 'p3', name: 'Bo Lin', email: 'bo@example.com', role: 'copy', state: 'waiting', boxes: [] },
];
const row = (o = {}) => ({ id: 'r1', name: 'Lease.pdf', state: 'open', order: 'order', made: '2026-12-23T10:00:00Z', pdf: '/d/Lease.pdf', message: 'Before Friday, please.', by: '2026-12-25', people, ...o });
const js = JSON.stringify;

// ---- the copy that goes out
const plain = await b64(await lease());
const own = await nx('rqFields', plain);
ok(own.signed === false && own.own.length === 0, 'a plain PDF has no signature fields of its own', own);
const made = await nx('rqBoxes', plain, js(row()));
const there = JSON.parse(made.people), out = await read(made.pdf);
ok(there[0].boxes[0].field === 'Asha Rao signature' && there[0].boxes[1].field === 'Asha Rao date', 'each box has a field of its own name', there[0].boxes);
ok(out.getForm().getFields().map((f) => f.getName()).join() === 'Asha Rao date', 'the date is a form field, the signature a drawn box', out.getForm().getFields().map((f) => f.getName()));
const sent = row({ people: there, latest: '/d/Lease to sign.pdf' });

// ---- whose turn, the emails
ok(js(await nx('rqTurn', js(sent))) === js({ ids: ['p1'], all: false }), 'in order: the first one');
ok(js((await nx('rqTurn', js({ ...sent, order: 'all' }))).ids) === js(['p1', 'p2']), 'all at once: everyone');
const [mail] = (await nx('rqEmails', js(sent), ['p1'], 'ask')).list;
ok(mail.to === 'Asha Rao <asha@example.com>' && mail.subject === 'Please sign: Lease' && js(mail.attach) === js(['latest']), 'to, subject and the PDF', mail);
ok(mail.body.startsWith('Hello Asha,\n\nBefore Friday, please.') && mail.body.includes('by Friday 25 December') && mail.body.includes('on page 1: signature and date'), 'the words', mail.body);
const [again] = (await nx('rqEmails', js({ ...sent, people: there.map((p) => (p.id === 'p1' ? { ...p, thread: 't1', messageId: '<a@x>', references: '<a@x>' } : p)) }), ['p1'], 'remind')).list;
ok(again.thread === 't1' && again.inReplyTo === '<a@x>' && again.subject === 'Re: Please sign: Lease' && again.attach.length === 0, 'a reminder goes in the same conversation', again);

// ---- what his mail says
const at = Date.parse('2026-12-23T10:05:00Z');
const ready = { ...sent, people: there.map((p) => (p.id === 'p1' ? { ...p, state: 'ready', readyAt: '2026-12-23T10:04:00Z', sent: '/d/Lease to sign.pdf' } : p)) };
const m = (o) => ({ id: 'm1', mine: true, draft: false, at, from: 'Me', fromAddr: 'me@example.com', to: 'Asha Rao <asha@example.com>', cc: '', subject: 'Please sign: Lease', messageId: '<m1@x>', references: '', attachments: [{ id: 'a1', name: 'Lease to sign.pdf', mime: 'application/pdf' }], ...o });
const thread = (...l) => js({ id: 't1', messages: l });
ok((await nx('rqMail', js(ready), 'p1', [thread(m({ draft: true }))])).say === null, 'a draft is not sent');
ok((await nx('rqMail', js(ready), 'p1', [thread(m({ attachments: [] }))])).say === null, 'nor an email without the PDF');
const went = JSON.parse((await nx('rqMail', js(ready), 'p1', [thread(m({}))])).say);
ok(went.state === 'sent' && went.sentHow === 'mail' && went.thread === 't1' && !went.reply, 'the sent message counts', went);
const back = JSON.parse((await nx('rqMail', js(ready), 'p1', [thread(m({}), m({ id: 'm2', mine: false, fromAddr: 'asha@example.com', at: at + 60000 }))])).say);
ok(back.state === 'sent' && back.reply.message === 'm2' && back.reply.file === 'a1', 'and a PDF back is seen', back);

// ---- a copy that comes back
/** someone writes in these boxes with a pen */
const written = async (pdf, boxes, words) => {
  const d = await read(pdf);
  for (const b of boxes) d.getPage(b.page).drawLine({ start: { x: b.rect[0] + 10, y: b.rect[1] + 8 }, end: { x: b.rect[2] - 10, y: b.rect[3] - 8 }, thickness: 3, color: rgb(0, 0, 0.6) });
  if (words) d.getPage(0).drawText(words, { x: 56, y: 600, size: 14 });
  return b64(d);
};
const none = await nx('rqLook', js(sent), 'p1', made.pdf, made.pdf);
ok(none.verdict === 'unsigned' && js(none.seen) === js(['empty', 'empty']) && none.head === 'Asha Rao hasn’t signed it yet', 'nothing signed is said', none);
const asha = await written(made.pdf, there[0].boxes), good = await nx('rqLook', js(sent), 'p1', asha, made.pdf);
ok(good.verdict === 'good' && js(good.seen) === js(['drawn', 'drawn']) && good.loose === false, 'boxes written in', good);
const typed = await (async () => { const d = await read(await written(made.pdf, there[0].boxes.slice(0, 1))); d.getForm().getTextField('Asha Rao date').setText('23 Dec 2026'); return b64(d); })();
ok((await nx('rqLook', js(sent), 'p1', typed, made.pdf)).seen[1] === 'typed', 'a date typed in its field');
const other = await nx('rqLook', js(sent), 'p1', await written(made.pdf, there[0].boxes, 'Rent is 90'), made.pdf);
ok(other.verdict === 'changed' && other.lines.some((l) => l.ok === false && l.text.includes('Rent is 90')), 'words changed are said', other);
ok(/isn’t a PDF/.test(await fails('rqLook', js(sent), 'p1', Buffer.from('no pdf').toString('base64'), made.pdf) ?? ''), 'a file that is no PDF is said');
const mine = await nx('rqLook', js({ ...sent, people: there.map((p) => (p.id === 'p1' ? { ...p, me: true } : p)) }), 'p1', typed, null);
ok(mine.head.startsWith('Your') || mine.head.startsWith('You'), 'his own copy is spoken of as his', mine);

// ---- the finished PDF
const daniel = await written(made.pdf, there[1].boxes);
const signed = (id, file) => ({ state: 'signed', signedAt: '2026-12-23T12:00:00Z', file, saw: 'Boxes are filled.' });
const all = { ...sent, order: 'all', people: there.map((p) => (p.id === 'p1' ? { ...p, ...signed('p1', '/d/a.pdf') } : p.id === 'p2' ? { ...p, ...signed('p2', '/d/b.pdf') } : p)) };
const whole = await nx('rqFinish', js(all), { '/d/Lease to sign.pdf': made.pdf, '/d/a.pdf': asha, '/d/b.pdf': daniel });
ok(whole.final && !whole.record && (await read(whole.final)).getPageCount() === 3, 'everyone\'s copies in one, with the record\'s page');
const both = await Promise.all(['p1', 'p2'].map((id) => nx('rqLook', js(all), id, whole.final, made.pdf)));
ok(both.every((l) => l.seen[0] === 'drawn'), 'both signatures are in it', both.map((l) => l.seen));
const loose = await nx('rqFinish', js({ ...all, people: all.people.map((p) => (p.id === 'p1' ? { ...p, loose: true } : p)) }), { '/d/Lease to sign.pdf': made.pdf, '/d/a.pdf': asha, '/d/b.pdf': daniel });
ok(!loose.final && (await read(loose.record)).getPageCount() === 1, 'a copy that can\'t be joined: only a record');
ok(/a\.pdf isn’t on this device/.test(await fails('rqFinish', js(all), { '/d/Lease to sign.pdf': made.pdf }) ?? ''), 'a copy that isn\'t here is said');

await browser.close();
console.log(failed ? `${failed} failed` : 'all passed');
process.exit(failed ? 1 : 0);
