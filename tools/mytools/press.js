// Says when he really presses something in a tool (MyToolWeb.swift puts this in every frame, in a script world the page can't see or
// speak for): only events the system made (isTrusted), so a change goes through only just after one. The page's own activation flag is
// no use here: WebKit sets it whenever the app runs a script in the page. A scroll ends in pointercancel, so it isn't a press.
(() => {
  const say = (type) => window.webkit.messageHandlers.nexusPress.postMessage(type);
  for (const k of ['pointerup', 'mousedown', 'keydown', 'click', 'drop']) addEventListener(k, (e) => { if (e.isTrusted) say('press'); }, true);
  // a list or a date is picked in the system's own sheet: only the change reaches the page (typed text has its keys)
  addEventListener('change', (e) => { if (e.isTrusted && /^(select-one|select-multiple|date|time|datetime-local|month|week|color|range|checkbox|radio)$/.test(e.target?.type ?? '')) say('press'); }, true);
})();
