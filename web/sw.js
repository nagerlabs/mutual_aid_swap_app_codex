// Elver's network-first web shell. Never store invitation URLs, user data,
// authentication redirects or Flutter code in Cache Storage.
'use strict';

const CACHE = 'elver-shell-v2';
const PAGES = new Map([
  ['/', '/'], ['/index.html', '/'],
  ['/get', '/get'], ['/invite', '/get'], ['/landing.html', '/get'],
  ['/privacy.html', '/privacy.html'], ['/child-safety.html', '/child-safety.html'],
]);
const ASSETS = new Set([
  '/manifest.json', '/favicon.png', '/documents.css',
  '/icons/Icon-192.png', '/icons/Icon-512.png', '/icons/Icon-maskable-512.png',
  '/icons/qr-get.png', '/assets/assets/illustrations/street.jpg',
]);

function cacheable(response, page) {
  return response.status === 200 && !response.redirected &&
    !/no-store|private/i.test(response.headers.get('cache-control') || '') &&
    page === (response.headers.get('content-type') || '').startsWith('text/html');
}

self.addEventListener('install', event => {
  event.waitUntil((async () => {
    const cache = await caches.open(CACHE);
    const pages = new Set(PAGES.values());
    await Promise.all([...pages, ...ASSETS].map(async path => {
      try {
        const response = await fetch(path, {cache:'reload', credentials:'omit'});
        if (cacheable(response, pages.has(path))) await cache.put(path, response);
      } catch (_) {
        // Optional assets must not prevent a first installation.
      }
    }));
    await self.skipWaiting();
  })());
});

self.addEventListener('activate', event => {
  event.waitUntil((async () => {
    // v1 stored full request URLs. Leave unrelated caches alone.
    await caches.delete('elver-shell-v1');
    await self.clients.claim();
  })());
});

self.addEventListener('fetch', event => {
  const request = event.request;
  if (request.method !== 'GET' || request.headers.has('range')) return;
  const url = new URL(request.url);
  if (url.origin !== self.location.origin) return;
  const page = request.mode === 'navigate';
  const key = page ? PAGES.get(url.pathname) :
    ASSETS.has(url.pathname) && !url.search ? url.pathname : null;
  if (!key) return;

  // Return the network response immediately. Keep the worker alive until
  // a successful, query-free update finishes writing its canonical key.
  const network = fetch(request);
  if (!url.search && key === url.pathname) {
    event.waitUntil(network.then(response => {
      if (!cacheable(response, page)) return;
      const copy = response.clone();
      return caches.open(CACHE).then(cache => cache.put(key, copy));
    }).catch(() => {}));
  }
  event.respondWith((async () => {
    let response;
    try {
      response = await network;
      if (response.status < 500) return response;
    } catch (_) {}
    try {
      const cached = await caches.match(key, {cacheName: CACHE});
      if (cached) return cached;
    } catch (_) {}
    return response || Response.error();
  })());
});
