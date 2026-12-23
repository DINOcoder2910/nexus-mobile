// Watching mode's half in the page (Dec 24 2026, his "every time I press something it opens a random page in a new tab"). Only in
// a tab with the mode on, in every frame, before the page's own scripts. One file for the laptop (webwatch.rs) and the iPad and
// iPhone (nexus-mobile Resources/watch.js, copied by tools/shared-cases/copy.sh): change it here. What it does:
// - a window the page asks for never opens: Nexus is asked ({ask}) and the page gets a stand-in, so a player that waits for its
//   pop-up goes on; an invisible sheet laid over the player to catch the tap is taken away
// - says what is on ({info}: show, episode, next) from the page, and where the video is ({video}) from whichever frame has it
// - does what Nexus's bar asks ({nexusWatchDo}: seek, skip, play, big), handed down through the frames
// Messages: iOS hears every frame; on the laptop a frame hands its words to the top page, which tells WebView2.
(() => {
  if (window.__nexusWatch) return;
  const top = window.top === window;
  const ios = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.nexusWatch;
  const say = (o) => { try {
    if (ios) ios.postMessage(o);
    else if (!top) window.top.postMessage({ nexusWatch: o }, '*');
    // (a string: Tauri's own listener, ahead of Nexus's, fails on anything else and then nobody hears it: fill.js `post`)
    else if (window.chrome && window.chrome.webview) window.chrome.webview.postMessage(JSON.stringify({ nexusWatch: o }));
  } catch { /* the page is going */ } };

  // ---- windows the page asks for
  const abs = (u) => { try { return new URL(String(u), location.href).href; } catch { return ''; } };
  let tap = null;
  const asked = (u) => { const url = u ? abs(u) : ''; if (url && !/^about:/.test(url)) say({ ask: url }); lift(); };
  const standIn = () => {
    const loc = { assign: asked, replace: asked, reload() {}, toString: () => 'about:blank' };
    Object.defineProperty(loc, 'href', { get: () => 'about:blank', set: asked });
    const no = () => {};
    const w = { closed: false, opener: null, close() { w.closed = true; }, focus: no, blur: no, postMessage: no, moveTo: no, moveBy: no, resizeTo: no, resizeBy: no, addEventListener: no, removeEventListener: no,
      document: { open: no, close: no, write: no, writeln: no, body: null } };
    Object.defineProperty(w, 'location', { get: () => loc, set: asked });
    return w;
  };
  const open = function open(u) { asked(u); return standIn(); };
  try { Object.defineProperty(window, 'open', { value: open, writable: false, configurable: false }); } catch { window.open = open; }

  // ---- invisible sheets over the player
  const site = (h) => h.replace(/^www\./, '').split('.').slice(-2).join('.');
  /** an empty layer laid over most of the page or of its player: nothing on it to read or press */
  const sheet = (el) => {
    if (!el || el === document.body || el === document.documentElement || !(el instanceof HTMLElement) || /^(VIDEO|IFRAME|CANVAS|BUTTON|INPUT)$/.test(el.tagName)) return false;
    const s = getComputedStyle(el);
    if (!/absolute|fixed/.test(s.position)) return false;
    if (Number(s.opacity) > 0.05 && (el.innerText.trim() || el.querySelector('img,svg,button,input,video,iframe,canvas'))) return false;
    const r = el.getBoundingClientRect(), area = (q) => Math.max(0, q.width) * Math.max(0, q.height);
    if (area(r) >= innerWidth * innerHeight * 0.5) return true;
    return [...document.querySelectorAll('iframe,video')].some((v) => {
      const q = v.getBoundingClientRect(), w = Math.min(r.right, q.right) - Math.max(r.left, q.left), h = Math.min(r.bottom, q.bottom) - Math.max(r.top, q.top);
      return area(q) > 20000 && w > 0 && h > 0 && w * h >= area(q) * 0.5;
    });
  };
  /** the sheet that caught the last tap goes (a player's own layer over its own video stays: it plays and pauses) */
  const lift = () => {
    const el = tap && Date.now() - tap.at < 1500 ? tap.el : null;
    if (!el || !sheet(el)) return;
    if (document.querySelector('video') && !el.closest('a[href]') && !(Number(getComputedStyle(el).zIndex) >= 1000)) return;
    el.style.setProperty('pointer-events', 'none', 'important');
  };
  for (const k of ['pointerdown', 'touchstart', 'mousedown']) window.addEventListener(k, (e) => { tap = { el: e.composedPath()[0], at: Date.now() }; }, { capture: true, passive: true });
  window.addEventListener('click', (e) => {
    if (!e.isTrusted) return;
    tap = { el: e.composedPath()[0], at: Date.now() };
    const a = e.composedPath().find((x) => x instanceof HTMLAnchorElement && x.href);
    if (!a || !sheet(a) && !sheet(tap.el)) return;
    let to; try { to = new URL(a.href); } catch { return; }
    if (site(to.hostname) === site(location.hostname)) return;
    e.preventDefault(); e.stopImmediatePropagation();
    a.style.setProperty('pointer-events', 'none', 'important');
    say({ ask: to.href });
  }, true);

  // ---- where the video is
  const main = () => [...document.querySelectorAll('video')].filter((v) => v.duration >= 60 && isFinite(v.duration)).sort((a, b) => b.duration - a.duration)[0];
  let told = 0;
  const report = (v, now) => {
    if (v !== main() || (!now && Date.now() - told < 5000)) return;
    told = Date.now();
    say({ video: { t: Math.round(v.currentTime), d: Math.round(v.duration), paused: v.paused, ended: v.ended } });
  };
  for (const [k, now] of [['timeupdate', false], ['play', true], ['pause', true], ['seeked', true], ['ended', true], ['durationchange', true]]) {
    document.addEventListener(k, (e) => { if (e.target instanceof HTMLVideoElement) report(e.target, now); }, true);
  }

  // ---- what is on (the top page)
  const EP = /(?:\bs(\d{1,2})[-_ ]?e(\d{1,4})(?!\d))|(?:(?:episode|episodio|épisode|folge|\bep)[-_/=. #]*(\d{1,4})(?!\d))/i;
  const numbers = (s) => { const m = EP.exec(s || ''); return m ? { season: m[1] ? +m[1] : null, episode: +(m[2] ?? m[3]), at: m.index } : null; };
  const clean = (s) => String(s || '').replace(/\s+/g, ' ').replace(/^\s*(watch|streaming)\s+/i, '').replace(/[\s\-–—|:,•(]+$/, '').trim().slice(0, 200);
  const seasonIn = (s) => { const m = /\bseason[-_ ]*(\d{1,2})\b/i.exec(s || ''); return m ? +m[1] : null; };
  const meta = (p) => document.querySelector(`meta[property="${p}"],meta[name="${p}"]`)?.content || '';
  const ld = () => {
    for (const s of document.querySelectorAll('script[type="application/ld+json"]')) {
      try {
        const v = JSON.parse(s.textContent), all = Array.isArray(v) ? v : v['@graph'] ?? [v];
        const e = all.find((x) => /^(TVEpisode|Episode)$/.test(x?.['@type']));
        if (e) return e;
      } catch { /* not JSON */ }
    }
    return null;
  };
  const img = (v) => { const u = Array.isArray(v) ? v[0] : v; const w = typeof u === 'object' && u ? u.url : u, s = w ? abs(w) : ''; return /^https:/.test(s) ? s : ''; };
  const plain = (u) => abs(u).split('#')[0].replace(/\/$/, '');
  /** the page of the episode `by` away: the link that is this address with the next number, else one that says so */
  const step = (ep, by) => {
    const here = plain(location.href), links = [...document.querySelectorAll('a[href]')].filter((a) => /^https?:$/.test(a.protocol) && a.hostname === location.hostname);
    if (ep != null && ep + by >= 0) {
      const m = EP.exec(here);
      if (m) {
        const digits = m[2] ?? m[3], end = m.index + m[0].length, to = String(ep + by);
        const want = [to, to.padStart(digits.length, '0')].map((n) => here.slice(0, end - digits.length) + n + here.slice(end));
        const a = links.find((x) => want.includes(plain(x.href)));
        if (a) return a.href;
      }
    }
    const word = by > 0 ? /^\W*next\b/i : /^\W*prev(ious)?\b/i;
    const a = links.find((x) => x.rel.split(' ').includes(by > 0 ? 'next' : 'prev')) ?? links.find((x) => word.test((x.innerText || x.getAttribute('aria-label') || x.title || '').trim()) && (ep == null || (numbers(x.href)?.episode ?? ep + by) === ep + by));
    return a && plain(a.href) !== here ? a.href : '';
  };
  const info = () => {
    const e = ld(), title = meta('og:title') || document.title, u = decodeURIComponent(location.pathname + location.search);
    const t = numbers(title), a = numbers(u);
    const episode = e && Number.isFinite(+e.episodeNumber) && e.episodeNumber !== '' ? +e.episodeNumber : t?.episode ?? a?.episode ?? null;
    const show = clean(e?.partOfSeries?.name) || clean(t ? title.slice(0, t.at) : title) || clean(document.title) || location.hostname;
    const season = seasonIn(show) ?? t?.season ?? a?.season ?? (e ? +e.partOfSeason?.seasonNumber || null : null) ?? seasonIn(u);
    return { url: location.href, show, episode, season, name: clean(e?.name), image: img(e?.image) || img(meta('og:image')), next: step(episode, 1), prev: step(episode, -1) };
  };
  let again = () => {};
  if (top) {
    let was = '';
    const look = () => { try { const i = info(), s = JSON.stringify(i); if (s !== was) { was = s; say({ info: i }); } } catch { /* a page being built */ } };
    again = () => { was = ''; look(); };
    document.addEventListener('DOMContentLoaded', look);
    window.addEventListener('load', look);
    setInterval(() => { if (!document.hidden && document.body) look(); }, 2000);
  }

  // ---- what Nexus's bar asks
  /** the player alone, as large as the page's space: everything else on the page is hidden, sheets and ads that come later too */
  const big = (on) => {
    document.querySelectorAll('.nexus-watch-big').forEach((x) => x.classList.remove('nexus-watch-big'));
    document.documentElement.classList.toggle('nexus-watch-on', false);
    if (!on) return;
    const size = (x) => { const r = x.getBoundingClientRect(); return r.width * r.height; };
    const v = [...document.querySelectorAll('iframe,video')].sort((a, b) => size(b) - size(a))[0];
    if (!v || size(v) < 20000) return;
    // (a page's own <video>: its player's box, so the player's own buttons come along)
    let el = v;
    if (v.tagName === 'VIDEO') while (el.parentElement && el.parentElement !== document.body && size(el.parentElement) <= size(v) * 1.25) el = el.parentElement;
    if (!document.getElementById('nexus-watch-style')) {
      const s = document.createElement('style'); s.id = 'nexus-watch-style';
      s.textContent = `html.nexus-watch-on,html.nexus-watch-on body{overflow:hidden!important;background:#000!important}
html.nexus-watch-on body *{visibility:hidden!important;transform:none!important;filter:none!important;backdrop-filter:none!important;perspective:none!important;contain:none!important;will-change:auto!important;container-type:normal!important}
html.nexus-watch-on .nexus-watch-big{visibility:visible!important;position:fixed!important;inset:0!important;width:100%!important;height:100%!important;max-width:none!important;max-height:none!important;margin:0!important;border:0!important;border-radius:0!important;z-index:2147483647!important;background:#000!important}
html.nexus-watch-on .nexus-watch-big *{visibility:inherit!important;transform:revert-layer!important}`;
      (document.head || document.documentElement).appendChild(s);
    }
    el.classList.add('nexus-watch-big');
    document.documentElement.classList.add('nexus-watch-on');
  };
  const act = (o) => {
    if (o.do === 'big') { if (top) big(!!o.on); return; }
    if (o.do === 'ask') again();
    const v = main();
    if (v) {
      if (o.do === 'seek' && v.currentTime < 5 && o.t < v.duration - 5) v.currentTime = o.t;
      if (o.do === 'skip') v.currentTime = Math.max(0, Math.min(v.duration - 1, v.currentTime + o.by));
      if (o.do === 'play') { if (v.paused) v.play().catch(() => {}); else v.pause(); }
      if (o.do === 'ask') report(v, true);
    }
    for (let i = 0; i < window.frames.length; i++) { try { window.frames[i].postMessage({ nexusWatchDo: o }, '*'); } catch { /* gone */ } }
  };
  window.addEventListener('message', (e) => {
    const d = e.data;
    if (!d || typeof d !== 'object') return;
    if (d.nexusWatchDo && !top && e.source === window.parent) { e.stopImmediatePropagation(); act(d.nexusWatchDo); }
    // (only a frame's window and video words: what is on is the top page's own to say)
    if (d.nexusWatch && top && !ios) { e.stopImmediatePropagation(); const { ask, video } = d.nexusWatch; if (ask) say({ ask: String(ask) }); if (video) say({ video }); }
  }, true);
  Object.defineProperty(window, '__nexusWatch', { value: { act, info } });
})();
