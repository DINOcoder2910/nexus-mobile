// Builds Resources/Tools/onenote.html: the laptop's OneNote importer (nexus renderer/src/onenote: the reader in WebAssembly, the
// converter and the importer, unchanged) with page.js around it, as one page the app runs out of sight (Sources/Boards/OneNoteJob.swift).
// Run it again when that code changes, then the test:
//   cd tools/onenote && npm install --no-save esbuild yaml prosemirror-model && node build.mjs <path to nexus> && node test.mjs <path to nexus>
import { build } from 'esbuild';
import fs from 'node:fs';
import path from 'node:path';
import { execSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const nexus = path.resolve(process.argv[2] || path.join(here, '../../../nexus'));
const src = path.join(nexus, 'renderer', 'src', 'onenote');
const out = path.resolve(here, '..', '..', 'Resources', 'Tools', 'onenote.html');
let rev = process.env.NEXUS_REV || '';
if (!rev) try { rev = execSync('git rev-parse --short HEAD', { cwd: nexus, encoding: 'utf8' }).trim(); } catch { rev = path.basename(nexus); }

const nexusPlugin = { name: 'nexus', setup(b) {
  b.onResolve({ filter: /^onenote\// }, (a) => ({ path: path.join(src, a.path.slice(8)) }));
  // (a .zip is opened by the backend, onenote.rs, so source.js's own way to open one stays out)
  b.onResolve({ filter: /^jszip$/ }, () => ({ path: 'jszip', namespace: 'none' }));
  b.onLoad({ filter: /.*/, namespace: 'none' }, () => ({ contents: 'export default null' }));
} };
const r = await build({ entryPoints: [path.join(here, 'page.js')], bundle: true, format: 'iife', globalName: 'nxOneNote', minify: true, write: false,
  plugins: [nexusPlugin], nodePaths: [path.join(nexus, 'node_modules'), path.join(here, 'node_modules')], loader: { '.wasm': 'binary' }, platform: 'browser', target: 'safari17', legalComments: 'none', charset: 'utf8', metafile: true });
const js = r.outputFiles[0].text.replace(/<\/script/gi, '<\\/script');
const html = `<!doctype html>
<html><head><meta charset="utf-8"><title>Import from OneNote</title>
<!-- Built by tools/onenote/build.mjs from nexus ${rev}. Do not edit by hand.
Holds onenote_parser 2.1.0, compiled to WebAssembly: Mozilla Public License 2.0 (https://mozilla.org/MPL/2.0/), source at
https://github.com/msiemens/onenote.rs (https://crates.io/crates/onenote_parser/2.1.0). -->
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline' 'wasm-unsafe-eval'">
</head><body><script>${js}</script></body></html>
`;
fs.writeFileSync(out, html);
if (process.argv.includes('--what')) console.log(Object.keys(r.metafile.inputs).join('\n'));
console.log('wrote onenote.html', (html.length / 1024).toFixed(0) + ' KB from nexus', rev);
