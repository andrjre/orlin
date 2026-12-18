// Orlin service worker: keeps the page and its static files on the phone, so
// Orlin opens when the Pi can't be reached. Always asks the Pi first (so a new
// deploy shows straight away) and falls back to the saved copy.
// Data (/api, /data) is not handled here: the page keeps it in IndexedDB and
// queues changes made offline (OFF in index.html).
const CACHE = 'orlin-shell-2';
const SHELL = ['/', '/manifest.json', '/icon.svg', '/zxing.min.js', '/portions.json', '/foods_uk.json', '/foods_chains.json'];

self.addEventListener('install', e => {
  e.waitUntil(caches.open(CACHE).then(c => Promise.all(SHELL.map(u => c.add(u).catch(() => {})))).then(() => self.skipWaiting()));
});
self.addEventListener('activate', e => {
  e.waitUntil(caches.keys().then(ks => Promise.all(ks.filter(k => k !== CACHE).map(k => caches.delete(k))))
    .then(() => self.clients.claim()));
});
self.addEventListener('fetch', e => {
  const req = e.request;
  if (req.method !== 'GET') return;
  const url = new URL(req.url);
  if (url.origin !== location.origin) return;
  const path = url.pathname === '/index.html' ? '/' : url.pathname;
  if (!SHELL.includes(path)) return;
  e.respondWith((async () => {
    const c = await caches.open(CACHE);
    try {
      const ctl = new AbortController();
      const t = setTimeout(() => ctl.abort(), 6000);
      const r = await fetch(req, { cache: 'no-store', signal: ctl.signal });
      clearTimeout(t);
      if (r.ok) c.put(path, r.clone());
      return r;
    } catch (err) {
      const hit = await c.match(path);
      if (hit) return hit;
      throw err;
    }
  })());
});
