// Offline and updates, through revision's service worker (https://revision.studio/usage/offline.md).
// The page says `app-update: manual`, so a new version never reloads by itself:
// it waits until the app is idle, which for Conquest means the home screen.
// Games survive a reload anyway (local games are saved, network games rejoin).

const updates = window.appUpdate; // typed by revision.d.ts

navigator.serviceWorker?.register('/_revision/sw.js?skip=legacy/,docs/,tests/,tv/,app/', { scope: '/' }).catch(() => {});

// The game's own service worker, from before revision, left caches named conquest-v1…v3.
window.caches?.keys().then((keys) => keys.filter((k) => k.startsWith('conquest-')).forEach((k) => caches.delete(k))).catch(() => {});

let busy = () => false;
/** What "in the middle of something" means for the app. */
export function setBusy(check: () => boolean) {
  busy = check;
}

/** Reloads to the new version, if there is one and nobody is in the middle of anything. */
export function updateWhenIdle() {
  if (updates?.waiting && !busy()) void updates.reload();
}
updates?.addEventListener('updatefound', updateWhenIdle);
