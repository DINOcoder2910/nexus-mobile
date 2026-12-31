// The view map's iPad and iPhone half (How Nexus works › View map; the laptop's half is nexus desktop/tools/viewmap.mjs): every
// screen of this app, how you get to it from the sidebar (iPad) or the tab bar (iPhone), the presses it takes, and where each of
// its buttons and links leads. Read from the Swift sources by pattern, never written by hand:
//   node tools/viewmap/gen.mjs                  write Resources/Tools/guide/viewmap.json (the app shows it; the laptop fetches it)
//   node tools/viewmap/gen.mjs --check          list what can't be placed (exit 1 when anything), changes nothing
//   node tools/viewmap/gen.mjs --stale          exit 1 when the written file isn't what the code says now
// What is read: the `Screen` enum and RootView.screenBody (App.swift), the sidebar's rows and foot icons and the iPhone's tabs and
// More (Sidebar.swift, App.swift), Settings' sections (SettingsView.swift, SettingsSections), and in every View: NavigationLink { SomeView(…) } (a
// page pushed on top), .sheet/.fullScreenCover { SomeView(…) } (a page over it), go(.screen) / screen = .screen (a screen), and the
// views it draws inside itself. A page with an `enum Tab` that says each tab's name and a `switch tab` that draws a View for each (How
// Nexus works) has every tab as a page of its own, a press further, the one it opens on none. A link built from a variable shows as the screen it sits in, not where it goes.
import fs from 'fs';
import path from 'path';
import { fileURLToPath } from 'url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');
const SRC = path.join(root, 'Sources');
const OUT = path.join(root, 'Resources/Tools/guide/viewmap.json');

/** the text of the bracketed block that opens at or after `from`, strings and comments skipped */
function blockAt(src, from) {
  const open = src.slice(from).search(/[{[(]/);
  if (open < 0) return { text: '', end: from };
  const start = from + open;
  let depth = 0;
  for (let i = start; i < src.length; i++) {
    const c = src[i];
    if (c === '/' && src[i + 1] === '/') { i = src.indexOf('\n', i); if (i < 0) break; continue; }
    if (c === '/' && src[i + 1] === '*') { i = src.indexOf('*/', i + 2) + 1; if (i <= 0) break; continue; }
    if (c === '"') { for (i++; i < src.length && src[i] !== '"'; i++) if (src[i] === '\\') i++; continue; }
    if (c === '{' || c === '[' || c === '(') depth++;
    else if (c === '}' || c === ']' || c === ')') { depth--; if (depth === 0) return { text: src.slice(start, i + 1), end: i + 1 }; }
  }
  return { text: src.slice(start), end: src.length };
}
const walk = (d) => fs.readdirSync(d, { withFileTypes: true }).flatMap((e) => (e.isDirectory() ? walk(path.join(d, e.name)) : e.name.endsWith('.swift') ? [path.join(d, e.name)] : []));
const strip = (s) => s.replace(/\/\/[^\n]*/g, (c) => ' '.repeat(c.length));
/** a page whose view's name isn't what he reads on it */
const PAGE = { SettingsNeedsPage: 'Needs you' };
const human = (s) => PAGE[s] ?? s.replace(/View$|Page$|Sheet$/, '').replace(/([a-z])([A-Z])/g, '$1 $2').replace(/^./, (c) => c.toUpperCase()).trim();

export function mobileMap() {
  const files = walk(SRC).map((f) => ({ rel: path.relative(root, f).replace(/\\/g, '/'), src: strip(fs.readFileSync(f, 'utf8')) }));
  // every View: its file and its text (a View's extensions add to it)
  const views = new Map();
  for (const f of files) {
    for (const m of f.src.matchAll(/\bstruct (\w+)(?:<[^>]*>)?\s*:\s*[^{]*\bView\b[^{]*\{/g)) {
      const b = blockAt(f.src, m.index + m[0].length - 1);
      views.set(m[1], { name: m[1], file: f.rel, text: b.text, at: m.index });
    }
  }
  for (const f of files) for (const m of f.src.matchAll(/^extension (\w+)\b[^{]*\{/gm)) {
    const v = views.get(m[1]);
    if (v) v.text += blockAt(f.src, m.index + m[0].length - 1).text;
  }
  // a nested View's text is its own, not its parent's too
  for (const v of views.values()) for (const w of views.values()) if (w !== v && w.file === v.file && w.at > v.at && v.text.includes(w.text) && w.text.length > 40) v.text = v.text.replace(w.text, '');

  const app = files.find((f) => f.rel === 'Sources/App.swift').src;
  const cases = [...blockAt(app, app.indexOf('enum Screen')).text.matchAll(/\bcase ([^\n]+)/g)].flatMap((m) => m[1].split(/,(?![^(]*\))/).map((x) => x.trim().split('(')[0]).filter(Boolean));
  const screenView = (() => { const i = app.indexOf('func screenBody'); return i < 0 ? '' : blockAt(app, app.indexOf('{', i)).text; })();
  /** each Screen case: the View it shows */
  const caseView = new Map();
  for (const m of screenView.matchAll(/case \.(\w+)[^:]*:\s*([\s\S]*?)(?=\n\s*case \.|\n\s*\}\s*\n\s*\}?$)/g)) {
    const v = [...m[2].matchAll(/\b([A-Z]\w+)\(/g)].map((x) => x[1]).find((n) => views.has(n) && n !== 'ContentUnavailableView');
    if (v) caseView.set(m[1], v);
  }

  // the edges: a page pushed (NavigationLink), a page over (sheet), a screen (go/screen =), a view drawn inside (embed)
  const SCREEN_REF = new RegExp(`(?:go\\(|screen = |selection = |append\\(|Screen)\\.(${cases.join('|')})\\b`, 'g');
  const labelAfter = (t, i) => {
    const s = t.slice(i, i + 700);
    const m = /^\s*label:\s*\{[\s\S]{0,200}?(?:Label|Text)\(\s*"([^"\\]*(?:\\.[^"\\]*)*)"/.exec(s);
    return m ? m[1].replace(/\\\(([^)]*)\)/g, '…') : '';
  };
  const labelAround = (t, i) => {
    const line = t.slice(t.lastIndexOf('\n', i) + 1, t.indexOf('\n', i) < 0 ? undefined : t.indexOf('\n', i));
    const m = /(?:Button|Label|Text|title:)\(?\s*"([^"\\]*)"/.exec(line) ?? /(?:Label|Text)\(\s*"([^"\\]*)"/.exec(t.slice(i, i + 300)) ?? /accessibilityIdentifier\("([^"]+)"\)/.exec(t.slice(i, i + 400));
    return m ? m[1].replace(/\\\(([^)]*)\)/g, '…') : '';
  };
  const toolSrc = views.get('StudyToolPage')?.text ?? '';
  const toolCases = new Map([...toolSrc.matchAll(/case "([\w-]+)":\s*([\s\S]*?)(?=\n\s*(?:case |default:))/g)].map((m) => [m[1], [...m[2].matchAll(/\b([A-Z]\w+)\(/g)].map((x) => x[1]).filter((n) => views.has(n)).pop()]));
  const toolPage = (k) => (k.startsWith('tool:') ? 'ChemToolScreen' : k === 'learn' || k.endsWith('-bench') ? 'LearnView' : k.startsWith('econ-') ? 'EconHome' : k.startsWith('english') ? 'EnglishHome' : toolCases.get(k) ?? 'CramView');
  for (const v of views.values()) {
    v.push = []; v.sheet = []; v.go = []; v.tabs = []; v.embed = new Set();
    const t = v.text;
    const used = [];
    // its tabs, by the names its enum says them with
    const tabEnum = t.search(/\benum Tab\b/), tabSwitch = t.search(/\bswitch tab \{/);
    if (tabEnum >= 0 && tabSwitch >= 0) {
      const names = new Map([...blockAt(t, tabEnum).text.matchAll(/case \.(\w+): return "([^"]+)"/g)].map((m) => [m[1], m[2]]));
      const first = /\bvar tab = Tab\.(\w+)/.exec(t)?.[1];
      const from = t.indexOf('{', tabSwitch);
      for (const m of blockAt(t, from).text.matchAll(/case \.(\w+):\s*([A-Z]\w+)\(/g)) if (names.has(m[1]) && views.has(m[2])) { v.tabs.push({ to: m[2], label: names.get(m[1]), opens: m[1] === first }); used.push([from + m.index, from + m.index + m[0].length]); }
    }
    for (const m of t.matchAll(/NavigationLink\s*\{\s*([A-Z]\w+)\(/g)) if (views.has(m[1])) { const b = blockAt(t, m.index + m[0].length - m[1].length - 2); v.push.push({ to: m[1], label: labelAfter(t, b.end) || human(m[1]) }); used.push([m.index, b.end]); }
    // a study tool opened by its shelf key (StudyShelf's host("cram")): the page StudyToolHost draws for that key
    for (const m of t.matchAll(/\bhost\(\s*"([\w:-]+)"\s*\)/g)) { const to = toolPage(m[1]); if (to) v.push.push({ to, label: /^\s*\{\s*(?:row|sub)\("([^"\\]*)"/.exec(t.slice(m.index + m[0].length, m.index + m[0].length + 200))?.[1] || human(to) }); }
    for (const m of t.matchAll(/\.(sheet|fullScreenCover|popover)\([^{]*\{\s*(?:\w+ in\s*)?(?:NavigationStack\s*\{\s*)?([A-Z]\w+)\(/g)) if (views.has(m[2])) { v.sheet.push({ to: m[2], label: human(m[2]) }); used.push([m.index, m.index + m[0].length]); }
    for (const m of t.matchAll(/navigationDestination\([^{]*\{\s*(?:\w+ in\s*)?([A-Z]\w+)\(/g)) if (views.has(m[1])) { v.push.push({ to: m[1], label: human(m[1]) }); used.push([m.index, m.index + m[0].length]); }
    for (const m of t.matchAll(SCREEN_REF)) if (!/case \.$/.test(t.slice(m.index - 6, m.index + 1))) v.go.push({ to: m[1], label: labelAround(t, m.index) });
    for (const m of t.matchAll(/\b([A-Z]\w+)\(/g)) if (views.has(m[1]) && m[1] !== v.name && !used.some(([a, b]) => m.index >= a && m.index < b)) v.embed.add(m[1]);
  }

  // what a screen shows: its View and every View drawn inside it (a few levels), and so all their links
  const closure = (name) => { const seen = new Set([name]); const q = [[name, 0]]; while (q.length) { const [n, d] = q.shift(); if (d >= 4) continue; for (const e of views.get(n)?.embed ?? []) if (!seen.has(e)) { seen.add(e); q.push([e, d + 1]); } } return [...seen]; };

  // the sidebar's rows (iPad and iPhone More), the iPad's foot icons, the iPhone's tabs
  const side = files.find((f) => f.rel === 'Sources/Shell/Sidebar.swift').src;
  const rows = [...side.matchAll(/\.init\(id: "(\w+)", screen: \.(\w+)(?:\("[^"]*"\))?, title: "([^"]+)"/g)].map((m) => ({ id: m[1], screen: m[2], title: m[3] }));
  // rows in an `if !pushes …` block: the iPad's sidebar only, never the iPhone's More (Exams while finals are on)
  const padOnly = (() => { const at = side.indexOf('var placeRows'); const out = []; for (let i = side.indexOf('if !pushes', at); i >= 0 && i < side.indexOf('let order', at); i = side.indexOf('if !pushes', i + 1)) out.push(...[...blockAt(side, i).text.matchAll(/id: "(\w+)"/g)].map((m) => m[1])); return out; })();
  const pushesOnly = (() => { const i = side.indexOf('if pushes {', side.indexOf('var placeRows')); return i < 0 ? [] : [...blockAt(side, i).text.matchAll(/id: "(\w+)"/g)].map((m) => m[1]); })();
  const footI = side.indexOf('private var footer');
  const foot = footI < 0 ? [] : [...blockAt(side, side.indexOf('{', footI)).text.matchAll(/\.init\(screen: \.(\w+)(?:\("[^"]*"\))?, title: "([^"]+)"/g)].map((m) => ({ screen: m[1], title: m[2] }));
  const moreRows = [...side.matchAll(/\brow\(\.(\w+)(?:\("[^"]*"\))?, "([^"]+)"/g)].map((m) => ({ screen: m[1], title: m[2] }));
  const tabs = [...app.matchAll(/phoneStack\(\.(\w+)[\s\S]{0,400}?\.tabItem \{ Label\("([^"]+)"/g)].map((m) => ({ tab: m[1], title: m[2] }));

  const title = new Map([...rows.map((r) => [r.screen, r.title]), ...foot.map((r) => [r.screen, r.title]), ...moreRows.map((r) => [r.screen, r.title])]);
  const LABEL = { workstream: 'A workstream', subject: 'A class', studyPage: 'A class › Study', oralPage: 'Spanish › Oral practice', studyTheme: 'Study › A theme', studyUnit: 'Study › A unit', bankQuestion: 'Question bank › A question', bank: 'Question bank', notebook: 'A notebook', school: 'A school’s page', learn: 'A class › Learn', boardSearch: 'Search boards', boards: 'Notebooks', files: 'Files', courses: 'Courses', canvas: 'From Canvas', exams: 'Exams', guide: 'How Nexus works' };
  const labelOf = (c) => title.get(c) ?? LABEL[c] ?? human(c);

  // Settings: its sections, by the names their rows have (SettingsFind)
  const settingsSrc = views.get('SettingsSections')?.text ?? '';
  const cards = [];
  const finds = fs.readFileSync(path.join(root, 'Packages/NexusCore/Sources/NexusCore/SettingsFind.swift'), 'utf8');
  const names = new Map([...finds.matchAll(/\.init\(key: "(\w+)", name: "([^"]+)"/g)].map((m) => [m[1], m[2]]));
  for (const m of settingsSrc.matchAll(/if shows\(W\.(\w+)\)/g)) {
    const h = names.get(m[1]) ?? human(m[1]);
    cards.push(h);
  }

  const device = (kind) => {
    const screens = new Map();
    const add = (id, o) => { if (!screens.has(id)) screens.set(id, { id, ...o }); return screens.get(id); };
    for (const c of cases) add(`screen/${c}`, { label: labelOf(c), group: 'Opened from a page', how: null, presses: null, view: caseView.get(c) ?? null });
    const reach = (id, how, group) => { const s = screens.get(id); if (s && (s.presses == null || how.length - 1 < s.presses)) { s.how = how; s.presses = how.length - 1; s.group = group; } };
    if (kind === 'ipad') {
      for (const r of rows) if (!pushesOnly.includes(r.id)) reach(`screen/${r.screen}`, ['Sidebar', r.title], 'Sidebar');
      for (const r of foot) reach(`screen/${r.screen}`, ['Sidebar foot', r.title], 'Sidebar foot');
      reach('screen/subject', ['Sidebar', 'a class'], 'A class');
    } else {
      // the iPhone's last tab holds every other place: More, renamed Go in the Dec 10 redesign (its title is read, not assumed)
      const moreTab = tabs.find((t) => t.tab === 'more' || t.tab === 'go')?.title ?? 'More';
      for (const t of tabs) if (t.tab !== 'subjects' && t.tab !== 'more' && t.tab !== 'go') reach(`screen/${t.tab}`, ['Tab bar', t.title], 'Tab bar');
      reach('screen/subject', ['Tab bar', 'Subjects', 'a class'], 'A class');
      for (const r of [...rows, ...moreRows]) if (!padOnly.includes(r.id)) reach(`screen/${r.screen}`, ['Tab bar', moreTab, r.title], moreTab);
    }
    // pages pushed or opened over a screen, and screens linked to: one more press each, from the nearest
    const viewScreen = new Map(); // a View that is a screen of its own -> its id
    for (const s of screens.values()) if (s.view && !viewScreen.has(s.view)) viewScreen.set(s.view, s.id);
    const todo = [...screens.values()].filter((s) => s.view);
    const linksOf = (s) => {
      const out = [];
      for (const n of closure(s.view)) {
        const v = views.get(n);
        for (const l of v.push) out.push({ to: viewScreen.get(l.to) ?? `page/${l.to}`, label: l.label, view: l.to, kind: 'push' });
        for (const l of v.tabs) out.push({ to: viewScreen.get(l.to) ?? `page/${l.to}`, label: l.label, view: l.to, kind: 'tab', opens: l.opens });
        for (const l of v.sheet) out.push({ to: viewScreen.get(l.to) ?? `page/${l.to}`, label: l.label, view: l.to, kind: 'sheet' });
        for (const l of v.go) out.push({ to: `screen/${l.to}`, label: l.label, kind: 'go' });
      }
      return out;
    };
    for (let i = 0; i < todo.length; i++) {
      const s = todo[i];
      s.links = linksOf(s);
      for (const l of s.links) if (l.to.startsWith('page/') && !screens.has(l.to)) {
        const p = add(l.to, { label: l.kind === 'sheet' ? `${l.label} (over ${s.label})` : `${s.label} › ${l.label}`, group: s.id === 'screen/settings' ? 'Settings' : l.kind === 'sheet' ? 'Opened over a page' : 'Opened from a page', how: null, presses: null, view: l.view });
        viewScreen.set(l.view, p.id);
        todo.push(p);
      }
    }
    for (let round = 0; round < 8; round++) {
      let changed = false;
      for (const s of screens.values()) if (s.presses != null) for (const l of s.links ?? []) {
        const t = screens.get(l.to);
        const presses = s.presses + (l.opens ? 0 : 1);
        if (!t || t === s || (t.presses != null && t.presses <= presses)) continue;
        t.presses = presses; t.how = [...s.how, l.label || labelOf(l.to.split('/')[1])]; t.viaLink = true; changed = true;
      }
      if (!changed) break;
    }
    for (const s of screens.values()) for (const l of s.links ?? []) { const t = screens.get(l.to); if (t && t !== s) (t.from ??= new Set()).add(s.id); }
    return [...screens.values()].map((s) => {
      const o = { id: s.id, label: s.label, group: s.group, how: s.how, presses: s.presses };
      if (s.viaLink) o.viaLink = true;
      if (s.id === 'screen/settings') o.cards = cards;
      const seen = new Set();
      const links = (s.links ?? []).filter((l) => l.to !== s.id && !seen.has(`${l.to}|${l.label}`) && seen.add(`${l.to}|${l.label}`)).map(({ to, label }) => ({ to, label }));
      if (links.length) o.links = links;
      if (s.from) o.from = [...s.from].sort();
      if (s.view) o.files = [views.get(s.view).file];
      return o;
    });
  };
  const ipadScreens = device('ipad'), iphoneScreens = device('iphone');
  // Go anywhere (⌘K on the iPad, the iPhone's search) opens these screens by name
  const ga = files.filter((f) => /GoAnywhere/.test(f.rel)).map((f) => f.src).join('\n');
  const goAnywhere = new Set(cases.filter((c) => new RegExp(`\\.${c}\\b`).test(ga)));
  for (const d of [ipadScreens, iphoneScreens]) for (const s of d) if (s.id.startsWith('screen/') && goAnywhere.has(s.id.slice(7))) s.goAnywhere = true;
  const problems = [];
  for (const c of cases) if (!caseView.has(c)) problems.push(`Screen.${c}: RootView.screenBody shows no View the map can find`);
  return { ipad: { device: 'ipad', screens: ipadScreens }, iphone: { device: 'iphone', screens: iphoneScreens }, problems };
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const args = process.argv.slice(2);
  const map = mobileMap();
  const text = `${JSON.stringify({ ipad: map.ipad, iphone: map.iphone }, null, 1)}\n`;
  if (args.includes('--check')) {
    for (const p of map.problems) console.log(`view map: ${p}`);
    console.log(`view map: ${map.ipad.screens.length} iPad screens, ${map.iphone.screens.length} iPhone screens, ${map.problems.length} can't be placed`);
    process.exit(map.problems.length ? 1 : 0);
  }
  if (args.includes('--stale')) {
    const now = fs.existsSync(OUT) ? fs.readFileSync(OUT, 'utf8') : '';
    if (now !== text) { console.log('view map: Resources/Tools/guide/viewmap.json is not what the code says now (node tools/viewmap/gen.mjs writes it)'); process.exit(1); }
    process.exit(0);
  }
  fs.writeFileSync(OUT, text);
  console.log(`view map: wrote ${path.relative(root, OUT)} (${map.ipad.screens.length} iPad, ${map.iphone.screens.length} iPhone screens)`);
}
