import type { Store } from '../../../../../packages/api-client/src/index';

// Only filter the already-authorized list. No network lookup or access grant.
export function searchStores(stores: readonly Store[], query: string): readonly Store[] {
 const term = query.trim().toLowerCase();
 if (!term) return stores;
 const numeric = term.replace(/[٠-٩۰-۹]/g, digit => String('٠١٢٣٤٥٦٧٨٩'.includes(digit)
  ? digit.charCodeAt(0) - 0x660 : digit.charCodeAt(0) - 0x6f0));
 return stores.filter(store => store.name.toLowerCase().includes(term) || String(store.id) === numeric);
}
