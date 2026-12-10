// The laptop's half of the View map, for this app's How Nexus works › View map (Sources/Screens/ViewMapView.swift): the laptop's
// map read from a nexus checkout (its desktop/tools/viewmap.mjs) and its suggestions (docs/viewmap-proposals.json), in one file.
//   node tools/viewmap/laptop.mjs ../nexus Resources/Tools/guide/viewmap-laptop.json      (tools/features/copy.sh runs it)
import fs from 'fs';
import path from 'path';
import { pathToFileURL } from 'url';

const [nexus = '../nexus', out = 'Resources/Tools/guide/viewmap-laptop.json'] = process.argv.slice(2);
const { laptopMap } = await import(pathToFileURL(path.resolve(nexus, 'desktop/tools/viewmap.mjs')).href);
const { screens } = laptopMap();
const { proposals } = JSON.parse(fs.readFileSync(path.resolve(nexus, 'docs/viewmap-proposals.json'), 'utf8'));
fs.writeFileSync(out, `${JSON.stringify({ laptop: { device: 'laptop', screens }, proposals }, null, 1)}\n`);
console.log(`view map: wrote the laptop's ${screens.length} screens and ${proposals.length} suggestions to ${out}`);
