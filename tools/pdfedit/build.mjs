// Builds Resources/PdfEdit/pdfedit.html: the laptop's Nexus PDF round 3 code (nexus desktop/src/pdf/edit/: Edit's words and pictures,
// the Pages tools, Make a PDF with Word, Excel and PowerPoint) as one page with window.nx (tools/pdfedit/engine.js), run by
// Sources/Pdf/PdfEngine.swift in a hidden web view, so the iPad changes a PDF exactly as the laptop does. Run it again when that code
// changes:
//   cd tools/pdfedit && npm install --no-save esbuild pdf-lib@1.17.1 pdfjs-dist@6.5.438 && node build.mjs <path to nexus>   (nexus/desktop with its npm ci
// done: pdf-lib, mammoth, marked, node-forge and the fonts PDF/A needs are taken from there)
// It also writes pdfreading.js beside it (engine-translate.js with pdf.js, loaded only when a PDF is translated).
// `node build.mjs <nexus> --node` also writes test-out/engine.cjs for test.mjs.
import { build } from 'esbuild';
import fs from 'node:fs';
import path from 'node:path';
import { execSync } from 'node:child_process';

const here = path.dirname(new URL(import.meta.url).pathname);
const nexus = path.resolve(process.argv[2] || '../../../nexus');
const mods = path.join(here, 'node_modules');
const out = path.resolve(here, '..', '..', 'Resources', 'PdfEdit');
let rev = process.env.NEXUS_REV || '';
if (!rev) try { rev = execSync('git rev-parse --short HEAD', { cwd: nexus, encoding: 'utf8' }).trim(); } catch { rev = path.basename(nexus); }

const nexusPlugin = {
  name: 'nexus',
  setup(b) {
    // one pdf-lib for the laptop's files and for engine.js: a name made by one copy isn't the same name to another
    b.onResolve({ filter: /^(pdf-lib|node-forge|marked|mammoth)$/ }, (a) => (a.pluginData === 'again' ? undefined : b.resolve(a.path, { resolveDir: path.join(nexus, 'desktop'), kind: a.kind, pluginData: 'again' })));
    b.onResolve({ filter: /^desktop\// }, (a) => ({ path: path.join(nexus, 'desktop', 'src', a.path.slice(8)) + '.ts' }));
    b.onResolve({ filter: /^\.\/(pageedit|content|flow|office|pics)$/ }, (a) => ({ path: path.join(a.resolveDir, a.path.slice(2)) + '.ts' }));
    // reading and sheets (engine-reading.js, engine-translate.js): pdf.js in its build for older Safaris, its worker in the same
    // file, and Nexus's own letters inside it (the other fonts the laptop's draw.ts names are only for PDF/A)
    b.onResolve({ filter: /^pdfjs-dist$/ }, () => ({ path: path.join(mods, 'pdfjs-dist', 'legacy', 'build', 'pdf.min.mjs') }));
    b.onResolve({ filter: /^pdfjs-worker$/ }, () => ({ path: path.join(mods, 'pdfjs-dist', 'legacy', 'build', 'pdf.worker.min.mjs') }));
    b.onResolve({ filter: /^pdfjs-dist\/.*\?url$/ }, (a) => ({ path: path.join(mods, a.path.replace('?url', '')), namespace: /Liberation/.test(a.path) ? 'dataurl' : 'nothing' }));
    b.onResolve({ filter: /^pdfjs-dist\/web\/pdf_viewer\.mjs$/ }, () => ({ path: 'viewer', namespace: 'nothing' }));
    // (draw.ts is here for its fonts only: the window's own jobs it can also run would bring the whole laptop app in)
    b.onResolve({ filter: /^\.\/jobs$/ }, (a) => (/[\\/]draw\.ts$/.test(a.importer) ? { path: 'jobs', namespace: 'jobs' } : undefined));
    b.onLoad({ filter: /.*/, namespace: 'jobs' }, () => ({ contents: 'export const pieces = () => [];' }));
    // (request.ts here is its words and rules only: the laptop's window, files and backend calls stay out)
    b.onResolve({ filter: /^\.\.\/(api|win|mail\/draftat)$|^\.\/io$/ }, (a) => (/[\\/]request\.ts$/.test(a.importer) ? { path: 'window', namespace: 'window' } : undefined));
    b.onLoad({ filter: /.*/, namespace: 'window' }, () => ({ contents: 'const no = () => { throw new Error("not on this device"); }; export const call = no, toMainWindow = no, mailDraftAt = no, openPdf = no, dirOf = no, joinPath = no, writePdf = no;' }));
    b.onLoad({ filter: /.*/, namespace: 'nothing' }, () => ({ contents: "export default ''" }));
    b.onLoad({ filter: /.*/, namespace: 'dataurl' }, (a) => ({ contents: fs.readFileSync(a.path), loader: 'dataurl' }));
    b.onResolve({ filter: /\.css$/ }, () => ({ path: 'empty', namespace: 'empty' }));
    b.onLoad({ filter: /.*/, namespace: 'empty' }, () => ({ contents: '' }));
  },
};
const opts = { entryPoints: [path.join(here, 'engine.js')], bundle: true, minify: true, write: false, plugins: [nexusPlugin], nodePaths: [path.join(nexus, 'desktop', 'node_modules'), path.join(here, 'node_modules')], loader: { '.ttf': 'base64', '.pfb': 'base64', '.icc': 'base64' }, legalComments: 'none', charset: 'utf8', define: { 'import.meta.url': '""' } };

const js = (await build({ ...opts, format: 'iife', globalName: 'nx', platform: 'browser', target: 'safari17' })).outputFiles[0].text;
fs.mkdirSync(out, { recursive: true });
const html = `<!doctype html>
<html><head><meta charset="utf-8"><title>Nexus PDF engine</title>
<!-- Built by tools/pdfedit/build.mjs from nexus ${rev}. Do not edit by hand. -->
</head><body><script>${js}</script><script>window.nxReady = true</script></body></html>
`;
fs.writeFileSync(path.join(out, 'pdfedit.html'), html);
const reading = (await build({ ...opts, entryPoints: [path.join(here, 'engine-translate.js')], format: 'iife', globalName: 'nxr', platform: 'browser', target: 'safari17' })).outputFiles[0].text;
fs.writeFileSync(path.join(out, 'pdfreading.js'), `/* Built by tools/pdfedit/build.mjs from nexus ${rev}. Do not edit by hand. */\n${reading}`);
console.log('wrote pdfreading.js', (reading.length / 1024).toFixed(0) + ' KB');
console.log('wrote pdfedit.html', (html.length / 1024).toFixed(0) + ' KB from nexus', rev);

if (process.argv.includes('--node')) {
  const cjs = (await build({ ...opts, format: 'cjs', platform: 'node', target: 'node20' })).outputFiles[0].text;
  fs.mkdirSync(path.join(here, 'test-out'), { recursive: true });
  fs.writeFileSync(path.join(here, 'test-out', 'engine.cjs'), cjs);
}
