// Builds Resources/MyTools/ (host.html, and press.js beside it): the page his own tools run in here (docs/data-format.md "Your tools" in nexus): the laptop's frame.ts
// and runtime.js as they are, and the Nexus css a tool may use, taken from the laptop's built screens by the same rule the laptop takes it
// from its own window (frame.ts CLASSES), with touch.css over it. Run it again when frame.ts, runtime.js, page.css or the kit's parts change:
//   (nexus/desktop) npm ci && npx vite build
//   (here) npm install --no-save esbuild && node build.mjs <path to nexus>        (needs Playwright's Chromium)
import { build } from 'esbuild';
import fs from 'node:fs';
import http from 'node:http';
import path from 'node:path';
import { createRequire } from 'node:module';
import { execSync } from 'node:child_process';
import { touchCss } from './hover.js';

const here = path.dirname(new URL(import.meta.url).pathname);
const nexus = path.resolve(process.argv[2] || path.join(here, '../../../nexus'));
const src = path.join(nexus, 'desktop/src/mytools'), dist = path.join(nexus, 'desktop/dist');
const out = path.resolve(here, '../../Resources/MyTools/host.html');
if (!fs.existsSync(path.join(dist, 'index.html'))) throw new Error(`build the laptop's screens first: cd ${nexus}/desktop && npx vite build`);
const req = createRequire(path.join(here, 'package.json'));
const { chromium } = req('playwright');

const plugin = { name: 'nexus', setup(b) {
  b.onResolve({ filter: /^nexus\// }, (a) => ({ path: path.join(src, a.path.slice(6)) }));
  b.onResolve({ filter: /\?raw$/ }, (a) => ({ path: path.join(a.resolveDir, a.path.slice(0, -4)), namespace: 'raw' }));
  b.onLoad({ filter: /.*/, namespace: 'raw' }, (a) => { const t = fs.readFileSync(a.path, 'utf8'); return { contents: a.path.endsWith('.css') ? touchCss(t) : t, loader: 'text' }; });
} };
const bundle = async (entry, more) => (await build({ bundle: true, format: 'iife', minify: true, write: false, plugins: [plugin], target: 'safari17', legalComments: 'none', ...entry, ...more })).outputFiles[0].text;

// 1. the css, asked of the laptop's own code (kitCss) in a page that has the laptop's stylesheets and nothing else
const taker = await bundle({ stdin: { contents: `${fs.readFileSync(path.join(src, 'frame.ts'), 'utf8')}\nexport { kitCss };`, resolveDir: src, loader: 'ts' } }, { globalName: 'taker' });
const sheets = [...fs.readFileSync(path.join(dist, 'index.html'), 'utf8').matchAll(/<link[^>]+href="([^"]+\.css)"/g)].map((m) => m[1]);
if (!sheets.length) throw new Error('no stylesheet in the built index.html');
const types = { '.css': 'text/css', '.woff2': 'font/woff2', '.js': 'text/javascript' };
const server = http.createServer((q, r) => {
  const u = decodeURIComponent(new URL(q.url, 'http://x').pathname);
  if (u === '/') { r.setHeader('content-type', 'text/html'); r.end(`<!doctype html>${sheets.map((s) => `<link rel="stylesheet" href="${s.replace(/^\.?\//, '/')}">`).join('')}`); return; }
  const f = path.join(dist, u);
  if (!f.startsWith(dist) || !fs.existsSync(f)) { r.statusCode = 404; r.end(); return; }
  r.setHeader('content-type', types[path.extname(f)] || 'application/octet-stream'); r.end(fs.readFileSync(f));
});
await new Promise((ok) => server.listen(0, '127.0.0.1', ok));
const browser = await chromium.launch();
let css;
try {
  const page = await browser.newPage();
  await page.goto(`http://127.0.0.1:${server.address().port}/`, { waitUntil: 'load' });
  await page.addScriptTag({ content: taker });
  css = await page.evaluate(() => window.taker.kitCss());
} finally { await browser.close(); server.close(); }
// (Chromium writes these without the prefix Safari still needs)
css = css.replace(/([;{]\s*)(user-select|backdrop-filter)(:[^;}]+)/g, '$1-webkit-$2$3; $2$3');
for (const need of ['.btn.primary', '.trow', '.seg', '--accent:', '--fs-title', '[data-ws', 'Gabarito', 'Onest', 'data-theme']) if (!css.includes(need)) throw new Error(`the kit's css has no ${need}`);
// (a viewer's :root names its cursor pictures; a tool has no use for them and no way to fetch them)
css = css.replace(/url\((?!"?data:)[^)]*\)/g, 'none');

// this repo is public: only his own look comes along, not the clients' (nexus design/editions)
css = css.replace(/[^{}]*\[data-look(?:-scope)?="?(?!nexus|community)[^{}]*\{[^{}]*\}/g, '');

css = touchCss(css);

// 2. the page
const js = await bundle({ entryPoints: [path.join(here, 'host.js')] });
let rev = process.env.NEXUS_REV || '';
if (!rev) try { rev = execSync('git rev-parse --short HEAD', { cwd: nexus, encoding: 'utf8' }).trim(); } catch { rev = 'local'; }
const safe = (s, tag) => { if (new RegExp(`</${tag}`, 'i').test(s)) throw new Error(`</${tag} in the ${tag}`); return s; };
const html = `<!doctype html><!-- built by tools/mytools/build.mjs from nexus ${rev}; don't edit -->
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; img-src data: blob:; font-src data:; base-uri 'none'; form-action 'none'">
<style>html,body{margin:0;height:100%;overflow:hidden;background:transparent}iframe{display:block;border:0;width:100%;height:100%}</style>
<style id="kit" media="not all">${safe(`${css}\n`, 'style')}</style></head><body><script>${safe(js, 'script')}</script></body></html>
`;
fs.mkdirSync(path.dirname(out), { recursive: true });
fs.writeFileSync(out, html);
fs.copyFileSync(path.join(here, 'press.js'), path.join(path.dirname(out), 'press.js'));
console.log(`Resources/MyTools/host.html: ${Math.round(html.length / 1024)} KB (css ${Math.round(css.length / 1024)} KB) from nexus ${rev}`);
