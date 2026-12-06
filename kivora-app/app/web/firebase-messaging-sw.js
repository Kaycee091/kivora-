// Kivora web push: shows notifications sent through Firebase Cloud Messaging
// and opens the page they are about when tapped.
//
// Firebase registers this file itself when the app asks for a push token.
// It holds no keys or settings: FCM delivers the message here as JSON
// ({ notification: { title, body }, data: { route, notification_id, ... } }).

self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', (event) => event.waitUntil(self.clients.claim()));

// Same rule as safeNotificationRoute in lib/core/services/push_service.dart:
// only app pages, anything else opens the notifications list.
function safeRoute(route) {
  const r = typeof route === 'string' ? route.trim() : '';
  const allowed = ['/chat', '/messages', '/member/', '/manager/'];
  const ok =
    r.startsWith('/') &&
    !r.includes('..') &&
    !r.includes('://') &&
    allowed.some((p) => r === p || r.startsWith(p.endsWith('/') ? p : p + '/'));
  return ok ? r : '/member/notifications';
}

self.addEventListener('push', (event) => {
  let msg = {};
  try {
    msg = event.data ? event.data.json() : {};
  } catch (_) {
    msg = {};
  }
  const n = msg.notification || {};
  const data = msg.data || {};
  event.waitUntil(
    (async () => {
      // With Kivora open and in front, its live notifications list already shows it.
      const windows = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
      if (windows.some((w) => w.focused)) return;
      await self.registration.showNotification(n.title || 'Kivora', {
        body: n.body || '',
        icon: 'icons/Icon-192.png',
        badge: 'icons/Icon-192.png',
        tag: data.notification_id || undefined, // the same notification never shows twice
        data: { route: safeRoute(data.route) },
      });
    })(),
  );
});

self.addEventListener('notificationclick', (event) => {
  event.notification.close();
  const route = safeRoute(event.notification.data && event.notification.data.route);
  // The app lives next to this file and uses hash routes (#/member/...).
  const url = new URL('./', self.location.href).href + '#' + route;
  event.waitUntil(self.clients.openWindow(url));
});
