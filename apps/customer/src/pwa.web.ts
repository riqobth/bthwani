export function registerCustomerPwa() {
  // Never let a worker intercept Metro's live development requests.
  if (__DEV__ || !('serviceWorker' in navigator)) return;
  void navigator.serviceWorker.register('/sw.js').catch(error => {
    console.warn('Customer service worker registration failed', error);
  });
}
