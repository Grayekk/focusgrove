/*
  FocusGrove – sw.js: praca offline (także po dodaniu do ekranu głównego).
  - Pliki aplikacji trafiają do pamięci przy instalacji.
  - Strony i pliki aplikacji: najpierw sieć (świeża wersja), bez sieci – z pamięci.
  - Zapytania do innych serwerów (Firebase, Google) nie są tu obsługiwane.
  Lista plików i skrót treści są wpisywane przy budowaniu.
*/
'use strict';
const VERSION = "1.7";
const HASH = "504525e216c4";
const APP = 'focusgrove-' + VERSION + '-' + HASH;
const CORE = ["./","app.css","app.js","chunks/chunk-4XHEXTJP.js","chunks/chunk-CILA2FZY.js","chunks/chunk-EPFJLHX5.js","chunks/cloud-impl-6BAZCACV.js","chunks/live-G72K4FGH.js","icons/apple-touch-icon.png","icons/icon-192.png","icons/icon-512.png","icons/icon-maskable-512.png","icons/icon.svg","icons/sc-25.png","icons/sc-60.png","icons/sc-calm.png","icons/sc-stats.png","licenses/LICENSE.txt","licenses/THIRD_PARTY_NOTICES.md","licenses/firebase-tslib.LICENSE.txt","licenses/idb.LICENSE.txt","manifest.webmanifest"];

self.addEventListener('install', (e) => {
  e.waitUntil((async () => {
    const c = await caches.open(APP);
    await c.addAll(CORE.map((u) => new Request(u, { cache: 'reload' })));
  })());
});

// Nowa wersja czeka, aż aplikacja poprosi o przełączenie („Dostępna nowa wersja – odśwież”).
self.addEventListener('message', (e) => {
  if (e.data === 'skip-waiting') self.skipWaiting();
});

self.addEventListener('activate', (e) => {
  e.waitUntil((async () => {
    for (const k of await caches.keys()) if (k.startsWith('focusgrove-') && k !== APP) await caches.delete(k);
    await self.clients.claim();
  })());
});

self.addEventListener('fetch', (e) => {
  const req = e.request;
  if (req.method !== 'GET') return;
  const url = new URL(req.url);
  if (url.origin !== location.origin) return;
  const scope = new URL(self.registration.scope);
  if (!url.pathname.startsWith(scope.pathname)) return;

  e.respondWith((async () => {
    const c = await caches.open(APP);
    if (req.mode === 'navigate') {
      try {
        const res = await fetch(req);
        if (res.ok) c.put(scope.pathname, res.clone());
        return res;
      } catch (_) {
        return (await c.match(scope.pathname)) || (await c.match('./')) || new Response('Offline', { status: 503 });
      }
    }
    try {
      const res = await fetch(req, { cache: 'no-cache' });
      if (res.ok && res.type === 'basic') c.put(req, res.clone());
      return res;
    } catch (_) {
      return (await c.match(req, { ignoreSearch: true })) || new Response('Offline', { status: 503 });
    }
  })());
});

self.addEventListener('notificationclick', (e) => {
  e.notification.close();
  e.waitUntil((async () => {
    const list = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
    for (const c of list) if ('focus' in c) return c.focus();
    return self.clients.openWindow(self.registration.scope);
  })());
});
