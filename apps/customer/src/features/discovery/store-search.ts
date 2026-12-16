import { parseIntegerInput, type PublishedStore } from '@bthwani/api-client';

// Normalize only for discovery. Keep labels, checkout identities and links intact.
function searchText(value: string) {
 return value.normalize('NFC').toLowerCase()
  .replace(/\u0640/g, '')
  .replace(/[\u064b-\u0652\u0670]/g, '')
  .replace(/[أإآٱ]/g, 'ا');
}

export type StoreFilters = { method?: 'pickup' | 'delivery'; acceptingNow?: boolean };

export function acceptsOrders(store: PublishedStore) {
 return store.acceptingOrders && (!store.scheduleEnabled || store.openNow);
}

export function searchPublishedStores(stores: PublishedStore[], query: string, filters: StoreFilters = {}) {
 const text = query.trim();
 if (!text && !filters.method && !filters.acceptingNow) return stores;
 const terms = searchText(text).split(/\s+/).filter(Boolean);
 if (text && !terms.length) return [];
 const id = parseIntegerInput(text, 1, Number.MAX_SAFE_INTEGER);
 return stores.filter(store => {
  if (filters.acceptingNow && !acceptsOrders(store)) return false;
  if (filters.method === 'pickup' && !store.pickupEnabled) return false;
  if (filters.method === 'delivery' && !store.deliveryEnabled) return false;
  if (!text || store.id === id) return true;
  const fields = [store.name, store.city, store.activity].map(searchText);
  return terms.every(term => fields.some(field => field.includes(term)));
 });
}
