// The shared designs' page (Sources/Studio/StudioDesignView.swift): the laptop's design editor in one HTML file (nexus
// desktop/src/studio/link/app.tsx), as Resources/Tools/studio-design.html.
//   node tools/studio/copy.mjs ../nexus            builds it there (needs `npm ci` in nexus) and copies it
//   node tools/studio/copy.mjs <a design.html>     copies one already built
import { execFileSync } from 'child_process';
import fs from 'fs';
import os from 'os';
import path from 'path';
import { fileURLToPath } from 'url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..'), from = path.resolve(process.argv[2] ?? path.join(root, '../nexus'));
let file = from;
if (fs.statSync(from).isDirectory()) {
  file = path.join(fs.mkdtempSync(path.join(os.tmpdir(), 'studio-')), 'design.html');
  execFileSync('node', [path.join(from, 'desktop/tools/designpage.mjs'), file], { stdio: ['ignore', 'ignore', 'inherit'] });
}
let html = fs.readFileSync(file, 'utf8');
// A "<!--" in a script followed by a "<script" (both only words in the code) keeps the page's own </script> from ending it, and
// nothing runs: the same characters written so that HTML doesn't read them.
const at = html.indexOf('<script>'), open = html.slice(at).split('<!--').length - 1;
if (open) { html = html.slice(0, at) + html.slice(at).replaceAll('<!--', '\\x3c!--'); console.log(`${open} "<!--" in the script written another way`); }
if (!/__studioApp/.test(html)) throw new Error(`${file} isn't the designs' page`);
fs.writeFileSync(path.join(root, 'Resources/Tools/studio-design.html'), html);
console.log(`Resources/Tools/studio-design.html, ${(Buffer.byteLength(html) / 1048576).toFixed(1)} MB, version ${/data-version="(\w+)"/.exec(html)?.[1] ?? 'none'}`);
