export function registerPwa() {
  // Never let a worker intercept Metro's live development requests.
  if (__DEV__ || !('serviceWorker' in navigator)) return;
  void navigator.serviceWorker.register('/sw.js').catch(error => {
    console.warn('PWA service worker registration failed', error);
  });
}
