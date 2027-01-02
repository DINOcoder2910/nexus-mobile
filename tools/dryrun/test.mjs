// Tries Resources/Tools/dryrun.html in Chromium as the app would, with the engine's own made-up benches: it runs, a fix is tried, a wire
// comes off, everything that could go wrong is tried, two fingers zoom and one moves it. Pictures of it go to the second argument.
// Needs Playwright (PLAYWRIGHT_PATH when it isn't beside this) and a Chromium (CHROMIUM).
// Usage: node tools/dryrun/test.mjs [Resources/Tools/dryrun.html] [folder for pictures]
import path from 'node:path';
import { createRequire } from 'node:module';
import { fileURLToPath, pathToFileURL } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url)), page = path.resolve(process.argv[2] || path.join(here, '../../Resources/Tools/dryrun.html')), shots = process.argv[3];
const { chromium } = createRequire(import.meta.url)(process.env.PLAYWRIGHT_PATH || 'playwright');
const b = await chromium.launch({ executablePath: process.env.CHROMIUM || undefined });
let failed = 0; const ok = (c, what) => { if (!c) { failed++; console.log(`FAIL ${what}`); } };
for (const [name, width, height, theme] of [['phone', 393, 300, 'dark'], ['phone-light', 393, 300, 'light'], ['pad', 640, 1000, 'dark']]) {
  const c = await b.newContext({ viewport: { width, height }, deviceScaleFactor: 2, hasTouch: true }), p = await c.newPage();
  await p.goto(`${pathToFileURL(page).href}?theme=${theme}`);
  const all = () => p.evaluate(() => window.__dryHost ?? []), send = (m) => p.evaluate((x) => window.__dry(x), m);
  const wait = async (say, n = 1) => { try { await p.waitForFunction(([s, k]) => (window.__dryHost ?? []).filter((m) => m.say === s).length >= k, [say, n], { timeout: 20000 }); } catch { ok(false, `${name}: no ${say} ${n}`); } return (await all()).filter((m) => m.say === say).at(-1); };
  const ready = await wait('ready'); ok(ready?.kinds.length > 20 && ready.examples.length >= 4, `${name}: the kinds and examples`);
  // an example as the app saves it: its parts put on an empty bench
  await send({ do: 'example', key: 'weak' }); const ex = await wait('example'); ok(ex?.ops.length > 5, `${name}: the example`);
  const pickAll = (op, k) => ex.ops.filter((o) => o.op === op).map((o) => o[k]), bench = { about: ex.ops[0].about, parts: pickAll('addPart', 'part'), wires: pickAll('addWire', 'wire'), events: pickAll('addEvent', 'event'), expect: pickAll('addExpect', 'expect') };
  await send({ do: 'load', bench, sources: ex.sources, theme });
  const r = await wait('result'), main = r.result.findings.find((f) => f.key === r.main);
  ok(r.result.verdict === 'bad' && main?.fix && main.line > 0 && !('looks' in r.result), `${name}: the finding, its fix and its line`);
  ok(r.result.tracks.some((t) => t.limit) && JSON.stringify(r).length < 400000, `${name}: a small result (${JSON.stringify(r).length})`);
  ok(main?.assumed?.every((a) => a.label), `${name}: the numbers by name`);
  await p.waitForTimeout(250); if (shots) await p.screenshot({ path: path.join(shots, `${name}-restart.png`) });
  const where = () => p.evaluate(() => document.querySelector('.dry-stage > svg > g').getAttribute('transform'));
  const cdp = await c.newCDPSession(p), touch = (type, pts) => cdp.send('Input.dispatchTouchEvent', { type, touchPoints: pts.map(([x, y], id) => ({ x, y, id })) }), k = (s) => Number(/scale\(([\d.]+)/.exec(s)[1]);
  const v0 = await where(); await touch('touchStart', [[150, 20]]); await touch('touchStart', [[150, 20], [250, 20]]); for (let i = 1; i <= 8; i++) await touch('touchMove', [[150 - i * 6, 20], [250 + i * 6, 20]]); await touch('touchEnd', []);
  const v1 = await where(); ok(k(v1) > k(v0) * 1.6 && k(v1) < k(v0) * 2.4, `${name}: two fingers zoom (${v0} > ${v1})`);
  await p.click('[data-testid="dry-fit"]'); ok(await where() === v0, `${name}: back to the whole of it`);
  await send({ do: 'try', trial: { kind: 'fix', key: main.key, text: main.fix.text, ops: main.fix.ops } });
  const f = await wait('result', 2); ok(!f.result.findings.some((x) => x.key === main.key && x.level !== 'note') && f.trial.kind === 'fix' && f.tried, `${name}: the fix mends it`);
  await p.waitForTimeout(600); ok((await all()).filter((m) => m.say === 'time').length > 4 && (await all()).filter((m) => m.say === 'time').length < 20, `${name}: the time is told, not too often`);
  if (shots) await p.screenshot({ path: path.join(shots, `${name}-fix.png`) });
  await send({ do: 'choose', on: true }); await send({ do: 'pull', wire: bench.wires[0].id }); await wait('chose'); const x = await wait('result', 3); ok(x.trial.kind === 'break' && x.trial.key === `wire:${bench.wires[0].id}`, `${name}: a wire pulled`);
  if (shots) { await p.waitForTimeout(300); await p.screenshot({ path: path.join(shots, `${name}-wire.png`) }); }
  await send({ do: 'try', trial: null }); await wait('result', 4); await send({ do: 'pick', part: bench.parts[0].id }); const q = await wait('picked', 1); ok((await all()).some((m) => m.say === 'picked' && m.part?.settings.length), `${name}: a part picked ${JSON.stringify(q).slice(0, 80)}`);
  await send({ do: 'breaks' }); const d = await wait('breaksDone'); ok((await all()).filter((m) => m.say === 'break').length === d?.of && d.of > 5, `${name}: all that could go wrong`);
  await send({ do: 'run' }); const g = await wait('result', 5); ok(g.pressed && !g.tried, `${name}: Run`);
  // a part moved by hand, once he may: the finger on the motor, away and up again
  await send({ do: 'load', bench, sources: ex.sources, edits: true }); await p.waitForTimeout(200);
  const box = await p.locator('.dry-part').last().boundingBox(), at = [box.x + box.width / 2, box.y + box.height / 2];
  await touch('touchStart', [at]); for (let i = 1; i <= 6; i++) await touch('touchMove', [[at[0] - i * 3, at[1] + i * 8]]); await touch('touchEnd', []); await p.waitForTimeout(200);
  const moved = (await all()).filter((m) => m.say === 'edit').at(-1); ok(moved?.ops[0]?.op === 'move', `${name}: a part moved by hand (needs Stage's edit)`);
  ok(!(await all()).some((m) => m.say === 'error'), `${name}: errors ${JSON.stringify((await all()).filter((m) => m.say === 'error'))}`);
  await c.close();
}
await b.close(); console.log(failed ? `${failed} failed` : 'dry run page: all passed'); process.exit(failed ? 1 : 0);
