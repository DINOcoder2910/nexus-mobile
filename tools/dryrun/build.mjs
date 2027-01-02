// Dry run on the iPad and iPhone: the laptop's drawing and its engine (nexus desktop/src/dryrun/embed.tsx, which says at its top what the
// page and the app tell each other) built into one self-contained HTML file, Resources/Tools/dryrun.html, which Sources/DryRun shows in
// a web view. Run it again when anything in nexus desktop/src/dryrun changes. Needs `npm ci` in nexus desktop/.
// Usage: node tools/dryrun/build.mjs ../nexus
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url)), nexus = path.resolve(process.argv[2] ?? path.join(here, '../../../nexus'));
const out = path.resolve(process.argv[3] ?? path.join(here, '../../Resources/Tools/dryrun.html'));
const { padPage } = await import(pathToFileURL(path.join(nexus, 'desktop/tools/padpage.mjs')).href);
await padPage({ entry: 'src/dryrun/embed.tsx', name: 'NexusDryRun', tool: 'dryrun', title: 'Dry run', out });
