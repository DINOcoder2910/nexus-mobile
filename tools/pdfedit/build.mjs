// Builds Resources/PdfEdit/pdfedit.html: the laptop's Nexus PDF round 3 code (nexus desktop/src/pdf/edit/: Edit's words and pictures,
// the Pages tools, Make a PDF with Word, Excel and PowerPoint) as one page with window.nx (tools/pdfedit/engine.js), run by
// Sources/Pdf/PdfEngine.swift in a hidden web view, so the iPad changes a PDF exactly as the laptop does. Run it again when that code
// changes:
//   cd tools/pdfedit && npm install --no-save esbuild pdf-lib@1.17.1 mammoth@1.13.0 marked@18.0.14 && node build.mjs <path to nexus>
// (the versions are the laptop's, desktop/package.json). `node build.mjs <nexus> --node` also writes test-out/engine.cjs for test.mjs.
import { build } from 'esbuild';
import fs from 'node:fs';
import path from 'node:path';
import { execSync } from 'node:child_process';

const here = path.dirname(new URL(import.meta.url).pathname);
const nexus = path.resolve(process.argv[2] || '../../../nexus');
const out = path.resolve(here, '..', '..', 'Resources', 'PdfEdit');
let rev = process.env.NEXUS_REV || '';
if (!rev) try { rev = execSync('git rev-parse --short HEAD', { cwd: nexus, encoding: 'utf8' }).trim(); } catch { rev = path.basename(nexus); }

const nexusPlugin = {
  name: 'nexus',
  setup(b) {
    b.onResolve({ filter: /^desktop\// }, (a) => ({ path: path.join(nexus, 'desktop', 'src', a.path.slice(8)) + '.ts' }));
    b.onResolve({ filter: /^\.\/(pageedit|content|flow|office|pics)$/ }, (a) => ({ path: path.join(a.resolveDir, a.path.slice(2)) + '.ts' }));
    b.onResolve({ filter: /\.css$/ }, () => ({ path: 'empty', namespace: 'empty' }));
    b.onLoad({ filter: /.*/, namespace: 'empty' }, () => ({ contents: '' }));
  },
};
const opts = { entryPoints: [path.join(here, 'engine.js')], bundle: true, minify: true, write: false, plugins: [nexusPlugin], nodePaths: [path.join(here, 'node_modules')], legalComments: 'none', charset: 'utf8' };

const js = (await build({ ...opts, format: 'iife', globalName: 'nx', platform: 'browser', target: 'safari17' })).outputFiles[0].text;
fs.mkdirSync(out, { recursive: true });
const html = `<!doctype html>
<html><head><meta charset="utf-8"><title>Nexus PDF engine</title>
<!-- Built by tools/pdfedit/build.mjs from nexus ${rev}. Do not edit by hand. -->
</head><body><script>${js}</script><script>window.nxReady = true</script></body></html>
`;
fs.writeFileSync(path.join(out, 'pdfedit.html'), html);
console.log('wrote pdfedit.html', (html.length / 1024).toFixed(0) + ' KB from nexus', rev);

if (process.argv.includes('--node')) {
  const cjs = (await build({ ...opts, format: 'cjs', platform: 'node', target: 'node20' })).outputFiles[0].text;
  fs.mkdirSync(path.join(here, 'test-out'), { recursive: true });
  fs.writeFileSync(path.join(here, 'test-out', 'engine.cjs'), cjs);
}
