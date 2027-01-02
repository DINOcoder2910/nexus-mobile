// The shared pieces guard of the iPad and iPhone app (Dec 23 2026), the twin of nexus dev/unit-reuse.mjs: one shared view per job,
// so a behaviour is everywhere at once. A screen that draws its own task row, chip, undo bar, spinner line or colour fails here,
// with the piece to use instead. The pieces with pictures: Settings > About > Parts (Sources/Screens/PartsGallery.swift).
//
// Each rule has its owners (where the piece is drawn), an `allowed` list (every entry with its reason) and a `debt` list: files that
// still draw their own, and how many times. More than the listed number fails; fewer, or none, only prints a note, so nobody's push
// fails for fixing one. When you see the note, lower the number.
//
// Run: node tools/reuse/check.mjs [another checkout's folder] [--list: every place found, for writing a debt list]
// (needs only node; tools/swift-check/check.sh runs it, so ui-check.yml's plan job does too, without a Mac)
import { readFileSync, readdirSync, existsSync } from 'node:fs';
import { join, relative } from 'node:path';
import { fileURLToPath } from 'node:url';

const args = process.argv.slice(2);
const list = args.includes('--list');
const root = args.find((a) => !a.startsWith('--')) ?? fileURLToPath(new URL('../../', import.meta.url));
const src = join(root, 'Sources');

const files = new Map();
const walk = (d) => {
  for (const e of readdirSync(d, { withFileTypes: true })) {
    const p = join(d, e.name);
    if (e.isDirectory()) walk(p);
    else if (e.name.endsWith('.swift')) files.set(relative(root, p).replace(/\\/g, '/'), clean(readFileSync(p, 'utf8')));
  }
};
/** The code without its comments, line for line (a URL's "//" stays: only a "//" at the start or after a space is a comment). */
function clean(s) {
  return s.replace(/\/\*[\s\S]*?\*\//g, (c) => c.replace(/[^\n]/g, '')).split('\n').map((l) => l.replace(/(^|\s)\/\/.*$/, '$1'));
}
walk(src);

/** The lines a pattern is on. */
const lines = (code, re) => code.flatMap((l, i) => (re.test(l) ? [i + 1] : []));

const testData = { 'Sources/Common/TestHooks*.swift': 'made-up data for the UI tests', 'Sources/*/*Demo.swift': 'made-up data for the UI tests' };

const RULES = [
  {
    name: 'task row',
    use: 'draw the task with TaskRow (Sources/Common/TaskRow.swift): its sizes are row, card and lane, and `acts`, `after`, `below` hold what is the place\'s own',
    // the shared ring placed beside words of the screen's own, or a circle of its own that ticks a task
    find: (code) => lines(code, /\bTickRing\(|\btick\(\w+\) \} label: \{ Image\(systemName: "circle"\)|Image\(systemName: \w+\.done \? "checkmark\.circle(\.fill)?" : "circle"\)/),
    owners: ['Sources/Common/TaskRow.swift'],
    allowed: {
      'Sources/Common/PanelChecklist.swift': 'the Subtasks part: a line that is typed into, with the same ring',
      'Sources/Shell/AskNextList.swift': 'something to ask a person: its words without "Ask Ms Lee", under her name, with the same ring',
      'Sources/Applications/EssayLine.swift': 'an application\'s essay, written or not: no task',
      'Sources/Common/TaskDetailView.swift': 'the opened task itself, its title typed into beside the ring',
      'Sources/Calendar/CalendarGrids.swift': 'a task as a block of the calendar\'s day, 13 points high beside the events',
      'Sources/Screens/EveningParts.swift': 'the evening\'s task with where it goes when the day closes, the laptop\'s SlipRow with DayChoice',
      'Sources/Screens/DoneSky.swift': 'the evening\'s one task at a time, large, with its own buttons under it',
      'Sources/Screens/PlannerParts.swift': 'the Planner\'s chip of a task and of a repeat\'s day, one narrow line in a day\'s column',
      'Sources/Screens/WeekGoalsRow.swift': 'a goal of the week, a line of words: no task',
      'Sources/Studio/StudioComments.swift': 'a comment on a design, done or not: no task',
    },
    debt: {
      'Sources/Recordings/LiveCoach.swift': [1, 'joined before this guard saw it (live coach): TaskRow'],
      'Sources/Screens/TasksView.swift': [2, 'SubtaskList, the steps under a row: PanelChecklist or TaskRow(compact:); the ring in the Table look is one cell of a DataTable, not a row, and stays'],
      'Sources/Screens/TodayParts.swift': [1, 'a key date\'s card, or a repeat in the day\'s line'],
      'Sources/Screens/ClassCard.swift': [1, 'a class\'s homework: a circle of its own, no Undo of a repeat\'s day'],
      'Sources/Calendar/PlaceTasks.swift': [1, 'tasks to place on a day: TaskRow with the clock button as acts'],
      'Sources/Calendar/EventTasks.swift': [1, 'an event\'s tasks: a circle that doesn\'t tick'],
    },
  },
  {
    name: 'on/off style',
    use: 'use the system\'s Toggle as it is: the app\'s tint makes it Nexus\'s switch. A new look for every switch goes in Sources/Kit',
    find: (code) => lines(code, /:\s*(SwiftUI\.)?ToggleStyle\b|func makeBody\(configuration: ToggleStyle/),
    owners: ['Sources/Kit/**'],
    allowed: {}, debt: {},
  },
  {
    name: 'chip',
    use: 'say it with Chip (Sources/Common/Theme.swift): Chip(text:, icon:, color:, strong:)',
    // a word on a capsule of a tone with a chip's own small height (up to 4 points above and below). Left alone: buttons, counts
    // ("3" on a dot), several things in one capsule (a clock, a scope), and anything on black or glass (over a picture)
    find: (code) => code.flatMap((l, i) => {
      if (!/\.background\(.*\bCapsule\(\)/.test(l) || /Material|\.black/.test(l)) return [];
      const above = code.slice(Math.max(0, i - 6), i + 1).join('\n');
      const at = Math.max(above.lastIndexOf('Text('), above.lastIndexOf('Label('));
      if (at < 0) return [];
      const own = above.slice(at), before = above.slice(0, at).split('\n').slice(-3).join('\n');
      if (/^\s*\}|\bButton\b/m.test(own) || /^Text\("(\\\([^"]*\)|.)"\)/.test(own) || /\blabel: \{/.test(before)) return [];
      return /\.padding\(\.vertical, [1-4](\.\d)?\)/.test(own) ? [i + 1] : [];
    }),
    owners: ['Sources/Common/Theme.swift', 'Sources/Kit/**'],
    allowed: { 'Sources/LiveActivity/**': 'the Lock Screen\'s and the widgets\' own process, which has no Chip',
      'Sources/Search/GoAnywhereSheet.swift': 'the name of a key to press ("Tab"), the laptop\'s Key part',
      'Sources/Web/ReaderView.swift': 'the time left, floating on the reader\'s own paper',
      'Sources/Screens/NowBandView.swift': 'the clock on the line of the now band, white on green, no taller than the line',
    },
    debt: {
      // (left as they were on Dec 23, since iPad train 20 changes the same lines)
      'Sources/Study/MasteryView.swift': [2, '"felt hard", and what each tool knows'],
      'Sources/Mail/MailPeople.swift': [1, 'someone\'s role on their page'],
      'Sources/Screens/TodayParts.swift': [1, 'an all-day event, in its calendar\'s colour with ink words'],
    },
  },
  {
    name: 'undo bar',
    use: 'say what changed with store.toast = NexusStore.Toast(...) (with `change` it has Undo; `action` is a button of your own): UndoBar shows it on every screen',
    find: (code) => lines(code, /\bButton\("Undo"\)|\b(struct|func) \w*([tT]oast|Snackbar)\w*\s*[(:]/),
    owners: ['Sources/Common/UndoBar.swift', 'Sources/Store/NexusStore.swift'],
    allowed: {
      'Sources/Pdf/PdfAppView.swift': 'a keyboard command (⌘Z), not a bar',
      'Sources/Claude/ClaudeChatView.swift': 'the Undo of one change, on its card in the chat',
      'Sources/Claude/PlanWithClaude.swift': 'the Undo of one plan, on its card in the chat',
      'Sources/Claude/ClaudeDraft.swift': 'a mail in its waiting seconds, on the draft it was sent from: it is not a change to his files',
      'Sources/Common/CaptureSheet.swift': 'inside the capture box, which covers the screen\'s UndoBar',
      'Sources/Habits/EveningCheckIn.swift': 'the Undo of the evening\'s entry, on its card for as long as it shows',
      'Sources/Screens/RadarCard.swift': 'the Undo of one linked event, on its card',
      'Sources/Screens/YourDay.swift': 'the Undo of what Your day planned, on the card that says it',
      'Sources/Shell/DrawerPanel.swift': 'a ticked row keeps its place in the drawer, with Undo on it (Dec 19 2026)',
      'Sources/Study/UploadSheet.swift': 'the Undo of one filed upload, on its row',
      'Sources/Claude/LiveSession.swift': 'the Undo of what Live just did, beside its answer for as long as that shows',
      'Sources/Screens/SpeakersSection.swift': 'the Undo of one choice, beside it in Settings',
      'Sources/Sticky/StickyNotesView.swift': 'the Undo of a task just captured, on the note it stands on (branch claude/project-thread-2rjcsd)',
      'Sources/Boards/BoardController+Snap.swift': 'a word at the top of a board (UIKit), out of the pen\'s way; it has nothing to press',
    },
    debt: {
      'Sources/Pdf/PdfMindMapView.swift': [1, 'joined before this guard saw it: store.toast'],
      'Sources/Smaller/SmallerSheet.swift': [1, 'joined before this guard saw it: store.toast'],
      'Sources/TestLog/TrySheet.swift': [1, 'joined before this guard saw it: store.toast'],
      'Sources/Translate/TranslateSheet.swift': [1, 'joined before this guard saw it: store.toast'],
      'Sources/Mail/MailView.swift': [1, 'MailPendingBar, "Sending…" with Undo: a toast that waits for the send'],
      'Sources/Recordings/LiveMoments.swift': [1, 'the pinned moment\'s bar'],
      'Sources/Screens/SmartHomeView.swift': [1, 'the note at the foot, with Undo'],
    },
  },
  {
    name: 'spinner with words',
    use: 'use LoadingNote("Reading the board") (Sources/Kit/OneTool.swift, on main with iPad train 20)',
    // a spinner with the words beside it, on its line or the next two
    find: (code) => code.flatMap((l, i) => {
      const at = l.indexOf('ProgressView()');
      if (at < 0) return [];
      const rest = [l.slice(at), code[i + 1] ?? '', code[i + 2] ?? ''].join('\n');
      return /^ProgressView\(\)(\.(controlSize|tint|scaleEffect)\([^)]*\))*\s*[;\n]\s*Text\(/.test(rest) ? [i + 1] : [];
    }),
    owners: ['Sources/Kit/**'],
    allowed: { 'Sources/Shell/OpeningSign.swift': 'the sign over the whole window while a board opens' },
    // (LoadingNote came after all of these)
    debt: {
      'Sources/Common/CleanWords.swift': [1, 'LoadingNote'],
      'Sources/Pdf/PdfRequestViews.swift': [2, 'LoadingNote'],
      'Sources/Pdf/PdfSeal.swift': [1, 'LoadingNote'],
      'Sources/Translate/TranslateSheet.swift': [1, 'LoadingNote'],
      'Sources/Claude/ClaudeChatView.swift': [1, 'LoadingNote'],
      'Sources/Claude/DayBriefCard.swift': [1, 'LoadingNote'],
      'Sources/English/EnglishQuoteFinder.swift': [1, 'LoadingNote'],
      'Sources/English/EnglishWriteViews.swift': [1, 'LoadingNote'],
      'Sources/Habits/EveningCheckIn.swift': [1, 'LoadingNote'],
      'Sources/Mail/MailClaude.swift': [1, 'LoadingNote'],
      'Sources/Pdf/PdfAllTools.swift': [1, 'LoadingNote'],
      'Sources/Pdf/PdfEditSheets.swift': [1, 'LoadingNote'],
      'Sources/Screens/DropView.swift': [1, 'LoadingNote'],
      'Sources/Screens/YourDay.swift': [1, 'LoadingNote'],
      'Sources/Search/BoardSearchView.swift': [1, 'LoadingNote'],
      'Sources/Spanish/OralPracticeView.swift': [3, 'LoadingNote'],
      'Sources/Spanish/SpanishChatView.swift': [2, 'LoadingNote'],
      'Sources/Spanish/SpanishPaperView.swift': [2, 'LoadingNote'],
      'Sources/Spanish/SpanishSessionView.swift': [1, 'LoadingNote'],
      'Sources/Spanish/SpanishWriting.swift': [1, 'LoadingNote'],
      'Sources/Studio/StudioDesignView.swift': [1, 'LoadingNote'],
      'Sources/Study/BankView.swift': [1, 'LoadingNote'],
      'Sources/Study/EconPaper1.swift': [3, 'LoadingNote'],
      'Sources/Study/UploadSheet.swift': [1, 'LoadingNote'],
      'Sources/Tutor/MathsCheck.swift': [1, 'LoadingNote'],
      'Sources/YouTube/YouTubeView.swift': [1, 'LoadingNote'],
    },
  },
  {
    name: 'raw colour',
    use: 'take the colour from Kit or Theme (Kit.ink, Kit.muted, Theme.accent, Theme.late, Theme.soon, Theme.workstream); a new one is a token in nexus design/tokens.json (Sources/Kit/Tokens.swift is written from it)',
    find: (code) => lines(code, /\b(UI)?Color\((displayP3Red|red|hue): |"#[0-9A-Fa-f]{6}"/),
    owners: ['Sources/Kit/**', 'Sources/Common/Theme.swift'],
    allowed: {
      ...testData,
      'Sources/Boards/**': 'the board: ink, paper, tape and highlighters are saved in the board\'s file as these colours, the same on the laptop',
      'Sources/Pdf/**': 'marks and fields written into the PDF, the same colours in any reader',
      'Sources/Writing/BlockLook.swift': 'the text colours and highlighters kept in the board\'s text',
      'Sources/LiveActivity/**': 'the Lock Screen\'s and the widgets\' own process, which has no Kit',
      'Sources/Wallet/WalletLook.swift': 'the faces of the cards and passes: each has the colour it has, light or dark, as a real one does',
      'Sources/Screens/SmartHomeRoom.swift': 'a picture of a room, the same in light and dark and the same colours as the laptop\'s smarthome.css',
      'Sources/Tutor/BoardTutor.swift': 'the tutor\'s marks on the board\'s picture',
      'Sources/Sticky/StickyNotesView.swift': 'the papers of the sticky notes, the same colours as on the laptop\'s desktop',
      'Sources/Tutor/TutorDrawer.swift': 'the tutor\'s ink on the board',
      'Sources/Web/ReaderView.swift': 'the reader\'s own papers (white, sepia, dark), picked by him',
      'Sources/Web/BrowserView.swift': 'a space\'s colour as it is stored, worked out from its parts',
      'Sources/Calendar/CalendarStore.swift': 'a calendar\'s own colour, worked out from its parts',
      'Sources/Calendar/OpenTime.swift': 'a subject\'s colour mixed with the ink, worked out from their parts',
      'Sources/Common/ModelView.swift': 'a 3D part\'s colour as its file gives it, and the plain grey of one without',
      'Sources/Ideas/BrainMap.swift': 'the night behind the map, the same in light and dark, as the laptop\'s brain.css',
      'Sources/Cards/CardTint.swift': 'a tag\'s and a choice\'s colours by the names their files keep, the same as on the laptop',
      'Sources/Ideas/BrainLinked.swift': 'the kinds of link, the same colours as on the laptop\'s map',
      'Sources/Screens/HomeSky.swift': 'the picture of the sky on Home, a set of colours for each part of the day',
      'Sources/Screens/DoneSky.swift': 'the light of the evening\'s sky, the same picture',
      'Sources/Screens/DropBand.swift': 'the edge of the island the drop band grows from, black as the device is',
      'Sources/Study/ExamRoadView.swift': 'the picture of the road to the exams: its sky, hills and ground',
      'Sources/Web/BrowserStart.swift': 'a space\'s colour worked out from its parts, and the tones of the sites\' letters',
    },
    debt: {
      'Sources/Workshop/BuildPage.swift': [2, 'a part that is ordered, and one that is missing: tones of the kit'],
      'Sources/Tutor/TutorPanel.swift': [1, 'the tutor\'s brand blue: Theme.claude'],
      'Sources/Printer/PrinterScreen.swift': [1, 'the live dot: Theme.late'],
      'Sources/Writing/MDLayoutManager.swift': [3, 'the Spanish marks and a found word: Theme.late, Theme.soon'],
      'Sources/Writing/MarkViews.swift': [1, 'a task mark\'s yellow: Theme.key'],
    },
  },
];

const glob = (g) => new RegExp('^' + g.split('**').map((p) => p.split('*').map((s) => s.replace(/[.+?^${}()|[\]\\]/g, '\\$&')).join('[^/]*')).join('.*') + '$');
const has = (globs, f) => globs.some((g) => glob(g).test(f));

let bad = 0;
const notes = [];
for (const r of RULES) {
  const found = new Map();
  for (const [f, code] of files) {
    if (has(r.owners, f)) continue;
    const at = r.find(code);
    if (at.length) found.set(f, at);
  }
  for (const [f, at] of found) {
    if (has(Object.keys(r.allowed), f)) continue;
    if (list) { console.log(`${r.name}\t${f}\t${at.length}\t${at.join(',')}`); continue; }
    const owed = r.debt[f]?.[0] ?? 0;
    if (at.length > owed) {
      bad++;
      console.log(`FAIL ${r.name}: ${f}:${at.join(',')} draws its own${owed ? ` (${at.length}, and its debt is ${owed})` : ''}\n  ${r.use}.\n  If it really is something else, add the file to the rule's \`allowed\` with the reason (tools/reuse/check.mjs).`);
    } else if (at.length < owed) notes.push(`${f}: ${at.length} left of ${owed} (${r.name}): lower its debt`);
  }
  for (const f of Object.keys(r.debt)) if (!found.has(f)) notes.push(`${f} ${existsSync(join(root, f)) ? 'draws none of its own now' : 'is gone'} (${r.name}): take it off the debt list`);
}
if (!list) {
  for (const n of notes) console.log('note:', n);
  const owed = RULES.map((r) => `${r.name} ${Object.values(r.debt).reduce((n, d) => n + d[0], 0)}`).join(', ');
  console.log(bad ? `shared pieces: ${bad} file${bad === 1 ? '' : 's'} to change` : `shared pieces: every screen uses them (still owed: ${owed})`);
}
process.exit(bad ? 1 : 0);
