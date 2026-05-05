// Service worker minimaliste pour rendre le site Crafter installable comme PWA.
// Stratégie : network-first pour HTML/API, cache-first pour les assets statiques.

const CACHE = 'crafter-v1'
const STATIC = [
  '/',
  '/index.html',
  '/login.html',
  '/register.html',
  '/account.html',
  '/checkout.html',
  '/checkout-demo.html',
  '/assets/styles.css',
  '/assets/auth.js',
  '/manifest.webmanifest'
]

self.addEventListener('install', (event) => {
  event.waitUntil(caches.open(CACHE).then((c) => c.addAll(STATIC)).catch(() => {}))
  self.skipWaiting()
})

self.addEventListener('activate', (event) => {
  event.waitUntil(
    caches.keys().then((keys) =>
      Promise.all(keys.filter((k) => k !== CACHE).map((k) => caches.delete(k)))
    )
  )
  self.clients.claim()
})

self.addEventListener('fetch', (event) => {
  const req = event.request
  const url = new URL(req.url)
  if (req.method !== 'GET') return
  if (url.pathname.startsWith('/api/')) return // pas de cache pour l'API
  if (url.pathname.startsWith('/downloads/')) return // pas de cache pour les binaires

  // network-first pour les pages HTML
  if (req.mode === 'navigate' || req.headers.get('accept')?.includes('text/html')) {
    event.respondWith(
      fetch(req)
        .then((res) => {
          const copy = res.clone()
          caches.open(CACHE).then((c) => c.put(req, copy)).catch(() => {})
          return res
        })
        .catch(() => caches.match(req).then((r) => r || caches.match('/index.html')))
    )
    return
  }

  // cache-first pour les assets
  event.respondWith(
    caches.match(req).then((cached) =>
      cached ||
      fetch(req).then((res) => {
        const copy = res.clone()
        caches.open(CACHE).then((c) => c.put(req, copy)).catch(() => {})
        return res
      })
    )
  )
})
