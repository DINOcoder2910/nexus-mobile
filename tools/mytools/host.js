// The page a tool of his own runs in on the iPad and iPhone (Resources/MyTools/host.html, built by build.mjs; Sources/MyTools/MyToolWeb.swift
// loads it): the laptop's two sandboxed frames (nexus desktop/src/mytools/frame.ts toolDoc) with the tool inside, and a wire between the
// tool and the app. It decides nothing: what a tool may read or change is the backend's say, and whether he is pressing is press.js's and the app's.
import { toolDoc } from 'nexus/frame.ts';
import touch from './touch.css?raw';
import { touchPage } from './hover.js';

const css = document.getElementById('kit').textContent;
const wire = window.webkit.messageHandlers.nexusMyTool;
let el = null;
const inner = () => { try { return el?.contentWindow?.[0] ?? null; } catch { return null; } };

window.addEventListener('message', (e) => {
  const m = e.data;
  if (!m || m.nexusTool !== 1 || !e.source || e.source !== inner()) return;
  wire.postMessage(JSON.stringify(m));
});

window.host = {
  /** put a tool on screen: {name, page, today, now, kept, theme} */
  open(t) {
    document.documentElement.dataset.theme = t.theme;
    el?.remove();
    el = document.createElement('iframe');
    el.title = t.name;
    el.setAttribute('sandbox', 'allow-scripts allow-forms');
    el.setAttribute('referrerpolicy', 'no-referrer');
    el.srcdoc = toolDoc(css, `<style>${touch}</style>${touchPage(t.page)}`, { today: t.today, now: t.now, kept: t.kept });
    document.body.append(el);
  },
  /** an answer to the tool, or news: his data changed, the look changed */
  say(m) {
    if (m.type === 'look') Object.assign(document.documentElement.dataset, m.data);
    inner()?.postMessage({ nexusTool: 1, ...m }, '*');
  },
};
