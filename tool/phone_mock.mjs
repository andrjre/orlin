// Serves web/index.html with made-up data, for looking at the phone page
// without the Pi or anyone's real data:
//   node tool/phone_mock.mjs [port]
// then e.g. headless Chrome at http://localhost:8098/#showTab('habits')
// (the part after # is run 1.5 s after load, so a screenshot can open a tab or sheet).
// POSTs answer {ok:true} and change nothing.
import { createServer } from 'node:http';
import { readFileSync, existsSync } from 'node:fs';
import { extname, join } from 'node:path';

const web = new URL('../web/', import.meta.url).pathname;
const port = +(process.argv[2] || 8098);
const day = n => { const d = new Date(); d.setDate(d.getDate() + n); return d.toISOString().slice(0, 10); };
const days = (n, f) => Object.fromEntries([...Array(n)].map((_, i) => [day(-i), f(i)]).filter(([, v]) => v));

const habits = [
  { name: 'Gym', emoji: '', quit: false, unit: '', goal: 1, period: 'week', target: 3, entries: days(30, i => i % 2 ? null : { v: 1 }) },
  { name: 'Study', emoji: '', quit: false, unit: 'min', goal: 60, entries: days(30, i => ({ v: 30 + (i * 17) % 70 })) },
  { name: 'Read', emoji: '', quit: false, unit: 'pages', goal: 20, entries: days(20, i => i % 3 ? { v: 10 + i } : null) },
  { name: 'Morning routine', emoji: '', quit: false, unit: '', goal: 3, parts: ['Make bed', 'Stretch', 'Vitamins'], entries: { [day(0)]: { v: 1, p: ['Stretch'] } } },
  { name: 'Water plants', emoji: '', quit: false, unit: '', goal: 1, entries: days(10, i => i % 4 ? null : { v: 1 }) },
];
const notes = [
  { id: 'n1', title: 'Processes and threads', folder: 'University/Operating Systems', modified: new Date().toISOString(),
    body: '# Processes\n\nA process is a program in execution. Each one has its own **address space**.\n\n## States\n\n- New\n- Ready\n- Running\n- Waiting\n- Terminated\n\n## Threads\n\nThreads share the address space of their process but each has its own stack and registers.\n\n| Process | Thread |\n| --- | --- |\n| Own memory | Shared memory |\n| Costly to switch | Cheap to switch |\n\n- [ ] Read chapter 4\n- [x] Make cards for states' },
  { id: 'n2', title: 'Limits', folder: 'Mathematics', modified: new Date(Date.now() - 864e5).toISOString(),
    body: 'The limit of f(x) as x approaches a is L if f(x) gets close to L.\n\n`lim x→0 sin(x)/x = 1`' },
  { id: 'n3', title: 'Shopping list', folder: '', modified: new Date(Date.now() - 3 * 864e5).toISOString(), body: '- [ ] Oats\n- [ ] Milk' },
  ...['Scheduling', 'Memory', 'Deadlock', 'File systems'].map((t, i) => ({ id: 'os' + i, title: t, folder: 'University/Operating Systems',
    modified: new Date(Date.now() - (i + 2) * 3600e3).toISOString(), body: `# ${t}\n\nNotes about ${t.toLowerCase()}.` })),
  { id: 'm2', title: 'Derivatives', folder: 'Mathematics', modified: new Date(Date.now() - 9 * 864e5).toISOString(), body: 'd/dx x² = 2x' },
];
const cards = [...Array(14)].map((_, i) => ({
  id: 'c' + i, deck: i < 4 ? 'Operating Systems' : i < 9 ? 'Operating Systems::Memory' : 'Mathematics',
  front: ['What is a process?', 'What does a thread share with its process?', 'Name the five process states.',
    'What is a context switch?', 'What is a PCB?', 'What is a race condition?', 'What is a semaphore?',
    'What is deadlock?', 'What is paging?', 'What is a limit?', 'What is a derivative?', 'sin(x)/x as x→0',
    'What is continuity?', 'What is an integral?'][i],
  back: 'A short answer for card ' + (i + 1) + '.\n\nWith a second line.',
  due: day(i % 3 ? 0 : 2), interval: 1, ease: 2.5, reps: i % 4,
}));
const data = {
  habits, tasks: [{ id: 't1', title: 'Post an item', done: false }, { id: 't2', title: 'Essay', parts: [{ t: 'Outline', d: true }, { t: 'Draft' }, { t: 'Edit' }] }],
  settings: { archived: [], pinned: [], calendars: [], taskTags: [] }, events: [],
  gym: [...Array(10)].map((_, i) => ({ id: 'g' + i, date: day(-i * 3), title: i % 2 ? 'Upper A' : 'Lower A', exercises: [] })),
  weight: [{ date: day(-30), kg: 82 }, { date: day(-10), kg: 80.6 }, { date: day(-1), kg: 79.8 }],
  water: {}, paychecks: [], flashcards: cards, flashcard_decks: ['Operating Systems', 'Mathematics'],
  review_log: days(14, i => [10 + i, 14 + i]),
  reselling: [
    { id: 'r1', name: 'Carhartt jacket', status: 'Delivered', putUp: day(-20) + 'T00:00:00.000', sold: day(-3) + 'T00:00:00.000', bought: 15, price: 45, profit: 27.5 },
    { id: 'r2', name: 'Nike tech fleece', status: 'Shipped', putUp: day(-12) + 'T00:00:00.000', sold: day(-1) + 'T00:00:00.000', bought: 20, price: 55, profit: 31 },
    { id: 'r3', name: 'Ralph Lauren shirt', status: 'Put Up', putUp: day(-9) + 'T00:00:00.000', bought: 6, price: 22 },
  ],
  goals: [
    { id: '1', title: 'Gym 3x a week until March', target: 3, current: 0, createdAt: day(-24) + 'T09:00:00.000', track: 'workouts', period: 'week', dueDate: '2027-03-01T00:00:00.000' },
    { id: '2', title: 'Liyals profit this month', target: 300, current: 0, createdAt: day(-10) + 'T09:00:00.000', track: 'profit', period: 'month' },
    { id: '3', title: 'Study 10 hours a week', target: 10, current: 0, createdAt: day(-20) + 'T09:00:00.000', track: 'study', period: 'week' },
    { id: '4', title: 'Read 12 books', target: 12, current: 4, metric: 'books', createdAt: day(-40) + 'T09:00:00.000', dueDate: day(20) + 'T00:00:00.000' },
    { id: '5', title: 'Get to 75 kg', target: 75, current: 0, createdAt: day(-30) + 'T09:00:00.000', track: 'weight', startKg: 82 },
  ],
  study_sessions: [], habit_order: [],
  cards_to_write: [
    { id: 'q1', front: 'What does a 95% confidence interval tell you?', deck: 'Concepts', tags: ['stats'], paper: 'Horizon paper', created: new Date().toISOString() },
    { id: 'q2', front: 'Why plot time on a log scale?', deck: 'Concepts', tags: ['stats'], paper: 'Horizon paper', created: new Date().toISOString() },
  ],
  rota: [
    { title: 'Upper A', gym: true, blocks: [{ muscle: 'Chest', exercises: [{ name: 'Chest press', scheme: '3 x 8-10' }] }] },
    { title: 'Lower A', gym: true, blocks: [{ muscle: 'Legs', exercises: [{ name: 'Leg press', scheme: '3 x 8-10' }] }] },
  ], health_settings: { kcal: 2400 }, favourite_foods: [], exams: [
    { id: 'e1', name: 'Operating Systems', date: day(12), deck: 'Operating Systems' }],
  calories: [], keywords: [], note_flags: [], custom_foods: [],
  // ROUTINES=path/to/routines.json (what the Mac writes to data/cache/routines.json).
  routines: process.env.ROUTINES && existsSync(process.env.ROUTINES) ? JSON.parse(readFileSync(process.env.ROUTINES, 'utf8')) : [],
};

const send = (res, code, body, type = 'application/json') => {
  res.writeHead(code, { 'Content-Type': type });
  res.end(typeof body === 'string' || Buffer.isBuffer(body) ? body : JSON.stringify(body));
};
let offline = false;
const posts = [];
createServer((req, res) => {
  const u = new URL(req.url, 'http://x');
  const p = u.pathname;
  // /__off and /__on act like the Pi going away and coming back; /__posts lists the writes received.
  if (p === '/__off') { offline = true; return send(res, 200, { ok: true }); }
  if (p === '/__on') { offline = false; return send(res, 200, { ok: true }); }
  if (p === '/__posts') return send(res, 200, posts);
  if (offline && (p.startsWith('/api/') || p.startsWith('/data/'))) return req.socket.destroy();
  if (req.method === 'POST') {
    let b = '';
    req.on('data', c => b += c);
    req.on('end', () => {
      let body = {};
      try { body = JSON.parse(b || '{}'); } catch (_) {}
      posts.push({ path: p, body });
      if (p === '/api/towrite/save') {
        const l = data.cards_to_write;
        let it = l.find(x => x.id === body.id);
        if (!it) { it = { id: 'new-q' + posts.length, created: new Date().toISOString() }; l.push(it); }
        Object.assign(it, { front: body.front, deck: body.deck, tags: body.tags, paper: body.paper });
        return send(res, 200, { ok: true, item: it });
      }
      if (p === '/api/towrite/delete') { data.cards_to_write = data.cards_to_write.filter(x => x.id !== body.id); return send(res, 200, { ok: true }); }
      if (p === '/api/flashcards/edit') {
        const { toWriteId, ...f } = body;
        if (toWriteId) data.cards_to_write = data.cards_to_write.filter(x => x.id !== toWriteId);
        let c = data.flashcards.find(x => x.id === body.id);
        if (!c) { c = { id: 'new-c' + posts.length, created: new Date().toISOString(), interval: 0, easeFactor: 2.5, lapses: 0, reviews: 0 }; data.flashcards.push(c); }
        Object.assign(c, f, { id: c.id });
        return send(res, 200, { ok: true, card: c });
      }
      if (p === '/api/rota/use' || p === '/api/rota/restore') {
        const r = p === '/api/rota/use' ? data.routines.find(x => x.name === body.name) : null;
        const prev = data.rota_previous;
        if (!r && !prev) return send(res, 404, { ok: false, error: 'nothing to bring back' });
        data.rota_previous = data.rota;
        data.rota = r ? r.rota : prev;
        data.settings = { ...data.settings, rotaRoutine: r ? r.name : undefined, rotaStart: body.today };
        return send(res, 200, { ok: true, rota: data.rota, settings: data.settings });
      }
      if (p === '/api/note/save') {
        const n = notes.find(x => x.id === body.id);
        if (n && body.base && body.base !== n.modified) return send(res, 409, { ok: false, conflict: true, note: n });
        const note = { ...(n || {}), id: body.id || 'new' + posts.length, title: body.title, folder: body.folder, body: body.body, modified: new Date().toISOString() };
        if (n) Object.assign(n, note); else notes.push(note);
        return send(res, 200, { ok: true, note });
      }
      send(res, 200, { ok: true });
    });
    return;
  }
  if (p === '/api/all') return send(res, 200, { habits, tasks: data.tasks, settings: data.settings, events: [], ical: {} });
  if (p === '/api/data') return send(res, 200, Object.fromEntries((u.searchParams.get('f') || '').split(',').map(k => [k, data[k] ?? null])));
  if (p === '/api/notes') return send(res, 200, notes.map(({ body, ...n }) => ({ ...n, preview: body.replace(/[#*`|\-[\]]/g, '').slice(0, 140) })));
  if (p === '/api/note') return send(res, 200, notes.find(n => n.id === u.searchParams.get('id')) || {});
  if (p.startsWith('/data/')) return send(res, 200, data[p.slice(6, -5)] ?? []);
  if (p.startsWith('/api/')) return send(res, 200, p.includes('calories') || p.includes('search') ? [] : {});
  const f = join(web, p === '/' ? 'index.html' : p.slice(1));
  if (!existsSync(f)) return send(res, 404, 'not found', 'text/plain');
  let body = readFileSync(f);
  if (p === '/' || p === '/index.html') {
    body = body.toString().replace('</body>',
      `<script>setTimeout(() => { if (location.hash.length > 1) eval(decodeURIComponent(location.hash.slice(1))); }, 1500);</script></body>`);
  }
  const types = { '.html': 'text/html', '.js': 'text/javascript', '.json': 'application/json', '.svg': 'image/svg+xml' };
  send(res, 200, body, types[extname(f)] || 'application/octet-stream');
}).listen(port, () => console.log(`phone mock on http://localhost:${port}`));
