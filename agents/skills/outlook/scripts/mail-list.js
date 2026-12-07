// Collect the items in the visible mail list (the active tab, for example
// "Fokusert" or "Annet"). The list is virtualized, so the script scrolls
// it and collects the labels on the way.
// Options: set window.__outlookOpts = {unreadOnly: true, max: 80} before
// this script to change the defaults.
(async () => {
  const opts = Object.assign({ unreadOnly: false, max: 80 }, window.__outlookOpts || {});
  const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
  const items = () => [...document.querySelectorAll('[role=listbox] [role=option]')];
  const scroller = [...document.querySelectorAll('*')]
    .filter((e) => e.scrollHeight > e.clientHeight + 50
      && /(auto|scroll)/.test(getComputedStyle(e).overflowY)
      && e.querySelector('[role=option]'))
    .at(-1);

  const seen = new Map();
  const collect = () => {
    for (const e of items()) {
      const label = (e.getAttribute('aria-label') || e.innerText || '').replace(/\s+/g, ' ').trim();
      if (label && !seen.has(label)) seen.set(label, { unread: label.startsWith('Ulest'), label: label.slice(0, 300) });
    }
  };

  if (scroller) scroller.scrollTop = 0;
  await sleep(500);
  collect();
  while (scroller && seen.size < opts.max) {
    const before = scroller.scrollTop;
    scroller.scrollTop += scroller.clientHeight;
    await sleep(700);
    collect();
    if (scroller.scrollTop === before) break;
  }
  if (scroller) scroller.scrollTop = 0;

  const all = [...seen.values()].slice(0, opts.max);
  return JSON.stringify({ scanned: all.length, items: opts.unreadOnly ? all.filter((i) => i.unread) : all });
})()
