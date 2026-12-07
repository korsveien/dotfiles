// Collect the events in the visible calendar view. Each event has an
// aria-label such as:
// "<title>, 11:35 til 12:00, onsdag, 2. desember 2026, <location>,
//  Av <organizer>, Busy, Regelmessig arrangement"
// The view loads the events after the page. The script polls for up to
// 10 seconds. An empty day returns [] after the timeout.
(async () => {
  const datePattern = /\d{1,2}\. [a-zæøå]+ \d{4}/;
  const read = () =>
    [...document.querySelectorAll('[aria-label]')]
      .map((e) => e.getAttribute('aria-label').replace(/\s+/g, ' ').trim())
      .filter((l) => datePattern.test(l));
  let labels = read();
  for (let i = 0; i < 20 && labels.length === 0; i++) {
    await new Promise((r) => setTimeout(r, 500));
    labels = read();
  }
  return JSON.stringify([...new Set(labels)]);
})()
