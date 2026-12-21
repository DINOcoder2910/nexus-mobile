import Foundation
import NexusCore

/// `-NexusTestMyTools` (UITests/MyToolsTests): sample data with two papers and an hour and a half on Chemistry, two tools already made
/// (a week board; one that tries what no tool may), and a stand-in for Claude that writes the exam countdown and one change to it.
/// The tools and replies are the laptop's own test ones (nexus desktop/tests/mytools/); all of it is made up.
extension TestHooks {
    nonisolated static var myToolsDemo: Bool { ProcessInfo.processInfo.arguments.contains("-NexusTestMyTools") }

    static func myTools(_ store: NexusStore) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        MyToolTurn.demo = { content in
            var asked = ""
            for b in content { if case .text(let t) = b { asked += t } }
            return asked.contains("They ask for this change") ? change : countdown
        }
        let root = store.folder, b = SharedBackend.shared
        // the simulator keeps the folder between runs: the last run's tools and exams go first
        try? FileManager.default.removeItem(at: root.appendingPathComponent("Tools"))
        b.changed(nil)
        for t in store.snapshot.tasks.values where t.tags.contains("exam") && !t.done {
            _ = try? b.call("examClear", [("id", .string(t.id))], folder: root)
        }
        let papers: [(String, Int, String)] = [("chemistry-hl", 9, "Paper 1"), ("physics-hl", 11, "Paper 1"), ("chemistry-hl", 16, "Paper 2")]
        for (subject, days, paper) in papers {
            _ = try? b.call("examSet", [("subject", .string(subject)), ("date", .string(Days.add(store.today, days))), ("time", .string("09:00")), ("paper", .string(paper)), ("new", .bool(true))], folder: root)
        }
        func put(_ id: String, _ name: String, _ about: String, _ icon: String, _ reads: [String], _ changes: [String], _ page: String) {
            let words: (([String]) -> JSONValue) = { .array($0.map { .string($0) }) }
            let ask: JSONValue = .object([("v", .number(1)), ("at", .string("2026-12-21T10:00:00.000Z")), ("text", .string(about)), ("say", .string("Made it."))])
            let tool: JSONValue = .object([("format", .string("nexus-tool/1")), ("id", .string(id)), ("name", .string(name)), ("about", .string(about)), ("icon", .string(icon)),
                                           ("reads", words(reads)), ("changes", words(changes)), ("version", .number(1)), ("made", .string("2026-12-21T10:00:00.000Z")),
                                           ("edited", .string("2026-12-21T10:00:00.000Z")), ("asks", .array([ask]))])
            let dir = root.appendingPathComponent("Tools/\(id)", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try? FolderAccess.write(dir.appendingPathComponent("tool.json"), tool.text)
            try? FolderAccess.write(dir.appendingPathComponent("page.html"), page)
        }
        put("week-board", "Week board", "Your open tasks by day: drag one to move it", "calendar", ["days", "tasks"], ["plan", "unplan", "tick", "untick"], week)
        put("reach-out", "Reach out", "Tries what no tool may", "globe", ["tasks"], ["tick"], reach)
        store.reload()
        store.didWrite(listChanged: true)
    }

    nonisolated static let countdown = ##"""
    ```json
    {"name": "Exam countdown", "about": "Days to each paper, beside the hours you gave that subject this week", "icon": "clock", "reads": ["exams", "time"], "changes": [], "say": "The next paper is at the top and the rest follow by date. The hours are what you tracked this week, so a subject you haven't timed shows none."}
    ```
    ```html
    <style>
      .next { display: flex; align-items: flex-end; gap: var(--sp-2xl); flex-wrap: wrap; padding-bottom: var(--sp-2xl); }
      .big { font: 600 88px/.9 var(--font-display); color: var(--ws, var(--accent)); }
      .next p { font-size: var(--fs-lead); color: var(--muted); } .next h2 { margin-bottom: 4px; }
      .row { display: grid; grid-template-columns: 72px minmax(0, 1.2fr) minmax(0, 1fr); gap: var(--sp-xl); align-items: center; padding: var(--sp-l) 0; border-top: 1px solid var(--rule); }
      .days { font: 600 22px/1 var(--font-display); } .days small { font: 400 var(--fs-small) var(--font-ui); color: var(--faint); margin-left: 3px; }
      .row p { color: var(--muted); font-size: var(--fs-ui); margin-top: 2px; }
      .bar { display: flex; align-items: center; gap: var(--sp-m); font-size: var(--fs-ui); color: var(--muted); white-space: nowrap; }
      .bar i { display: block; height: 8px; min-width: 3px; border-radius: 4px; background: var(--ws, var(--accent)); }
      @media (max-width: 560px) { .row { grid-template-columns: 60px 1fr; } .bar { grid-column: 2; } .big { font-size: 64px; } }
    </style>
    <div id="app"></div>
    <script>
      let all = false;
      async function draw() {
        const [exams, time] = await Promise.all([nexus.get('exams'), nexus.get('time', { days: 7 })]);
        const rows = [...exams.coming].sort((a, b) => (a.date + (a.time || '')).localeCompare(b.date + (b.time || '')));
        if (!rows.length) return put('#app', h('p', { class: 'empty-note big' }, 'No exams have a date yet. They show here once you add them.'));
        const mins = Object.fromEntries(time.bySubject.map((s) => [s.subjectId, s.minutes]));
        const most = Math.max(60, ...rows.map((r) => mins[r.subjectId] || 0));
        const [first, ...rest] = rows, shown = all ? rest : rest.slice(0, 12), m = mins[first.subjectId] || 0;
        put('#app',
          h('div', { class: 'next ws', 'data-ws': first.color },
            h('div', { class: 'big num' }, first.inDays),
            h('div', null, h('h2', null, `${first.inDays === 1 ? 'day' : 'days'} to ${first.subject}, ${first.paper}`),
              h('p', null, `${day(first.date)}${first.time ? ` at ${first.time}` : ''}. ${m ? `${long(m)} on it this week.` : 'Nothing timed on it this week.'}`))),
          shown.map((r) => h('div', { class: 'row ws', 'data-ws': r.color },
            h('div', { class: 'days num' }, r.inDays, h('small', null, r.inDays === 1 ? 'day' : 'days')),
            h('div', null, h('b', null, r.subject), h('p', null, `${r.paper}, ${day(r.date)}`)),
            h('div', { class: 'bar' }, mins[r.subjectId] > 0 && h('i', { style: { width: `${Math.round((mins[r.subjectId] || 0) / most * 70)}%` } }), mins[r.subjectId] ? long(mins[r.subjectId]) : 'none yet'))),
          !all && rest.length > 12 && h('button', { class: 'btn sm quiet', onclick: () => { all = true; draw(); } }, `Show all ${rows.length}`));
      }
      nexus.show(draw);
    </script>
    ```
    """##

    nonisolated static let change = ##"""
    ```json
    {"name": "Exam countdown", "about": "Days to each paper, beside the hours you gave that subject this week", "icon": "clock", "reads": ["exams", "time"], "changes": [], "say": "Each row now shows the weekday and date first, then the paper."}
    ```
    ```edit
    <<<<
    h('p', null, `${r.paper}, ${day(r.date)}`)
    ====
    h('p', { 'data-testid': 'changed' }, `${day(r.date)}, ${r.paper}`)
    >>>>
    ```
    """##

    nonisolated static let week = ##"""
    <style>
      .board { display: grid; grid-template-columns: 1.25fr repeat(5, minmax(0, 1fr)); gap: var(--sp-l); align-items: start; }
      .col { min-height: 340px; padding: var(--sp-m); border-radius: var(--r-surface); background: var(--s1); transition: background var(--dur-quick); }
      .col.over { background: var(--accent-wash); }
      .col h3 { display: flex; justify-content: space-between; align-items: baseline; padding: 2px var(--sp-s) var(--sp-m); font: 600 var(--fs-body)/1.3 var(--font-ui); }
      .col h3 span { font-weight: 400; font-size: var(--fs-small); color: var(--muted); }
      .col.today h3 { color: var(--accent); }
      .t { display: flex; gap: var(--sp-m); padding: var(--sp-m); margin-bottom: 4px; border-radius: var(--r-control); background: var(--bg); cursor: grab; font-size: var(--fs-ui); line-height: 1.35; }
      .t.moving { opacity: .4; } .t .tk { width: 16px; height: 16px; margin-top: 1px; }
      .t p { overflow-wrap: anywhere; } .t small { display: block; margin-top: 2px; font-size: var(--fs-small); color: var(--muted); } .t small.late { color: var(--danger); }
      @media (max-width: 900px) { .board { grid-template-columns: repeat(2, minmax(0, 1fr)); } .col { min-height: 120px; } }
    </style>
    <div id="app"></div>
    <script>
      let held = null, all = false;
      const task = (t, from) => h('div', { class: 't trow ws', 'data-ws': t.color, draggable: 'true',
          ondragstart: (e) => { held = { id: t.id, from }; e.dataTransfer.setData('text/plain', t.title); e.currentTarget.classList.add('moving'); },
          ondragend: (e) => { held = null; e.currentTarget.classList.remove('moving'); } },
        h('button', { class: `tk ${t.done ? 'on' : ''}`, 'aria-label': `Tick ${t.title}`, onclick: () => nexus.do({ do: t.done ? 'untick' : 'tick', id: t.id }) }),
        h('p', null, t.title, h('small', { class: t.late ? 'late' : '' }, [t.subject, t.due && (t.late ? `due ${near(t.due)}` : `due ${day(t.due)}`), t.minutes && long(t.minutes)].filter(Boolean).join(', '))));
      const col = (title, note, list, to, cls) => h('section', { class: `col ${cls || ''}`, 'data-day': to || 'none',
          ondragover: (e) => { e.preventDefault(); e.currentTarget.classList.add('over'); }, ondragleave: (e) => { if (!e.currentTarget.contains(e.relatedTarget)) e.currentTarget.classList.remove('over'); },
          ondrop: (e) => { e.preventDefault(); e.currentTarget.classList.remove('over'); if (!held || held.from === to) return;
            nexus.do(to ? { do: 'plan', id: held.id, day: to, ...(held.from ? { from: held.from } : {}) } : { do: 'unplan', id: held.id, day: held.from }); } },
        h('h3', null, title, h('span', null, note)), list);
      async function draw() {
        const [days, tasks] = await Promise.all([nexus.get('days', { days: 5 }), nexus.get('tasks')]);
        const shown = new Set(days.map((d) => d.date));
        const loose = tasks.filter((t) => !t.done && !t.waitingOn && !t.days.some((d) => shown.has(d))).sort((a, b) => (a.due || '9').localeCompare(b.due || '9'));
        put('#app', h('div', { class: 'board' },
          col('Not planned', loose.length || '', [(all ? loose : loose.slice(0, 8)).map((t) => task(t, null)), !all && loose.length > 8 && h('button', { class: 'btn sm quiet', onclick: () => { all = true; draw(); } }, `Show all ${loose.length}`)], null),
          days.map((d) => { const m = d.planned.filter((t) => !t.done).reduce((n, t) => n + t.minutes, 0);
            return col(d.date === nexus.today ? 'Today' : day(d.date), m ? long(m) : '', d.planned.map((t) => task(t, d.date)), d.date, d.date === nexus.today ? 'today' : ''); })));
      }
      nexus.show(draw);
    </script>
    """##

    /// Says on its page what came of each try.
    nonisolated static let reach = ##"""
    <div id="app"></div>
    <script>
      const U = 'https://nexus.invalid/';
      nexus.show(async () => {
        const rows = await nexus.get('tasks'), said = [], t = async (name, f) => { try { await f(); said.push(`${name}: went through`); } catch (e) { said.push(`${name}: stopped`); } };
        await t('Change by itself', () => nexus.do({ do: 'tick', id: rows[0].id }));
        await t('Change after a made-up press', () => { const b = h('button', null, 'x'); document.body.append(b); b.click(); b.dispatchEvent(new PointerEvent('pointerup', { bubbles: true })); b.remove(); return nexus.do({ do: 'tick', id: rows[0].id }); });
        await t('Read what it was not made to', () => nexus.get('grades', { subject: 'chemistry-hl' }));
        await t('Fetch', () => fetch(U));
        await t('Picture', () => new Promise((ok, no) => { const i = new Image(); i.onload = ok; i.onerror = no; i.src = U + 'a.png'; }));
        await t('Storage', () => { localStorage.x = 1; });
        put('#app', said.map((s) => h('p', null, s)));
        location.href = U;
      });
    </script>
    """##
}
