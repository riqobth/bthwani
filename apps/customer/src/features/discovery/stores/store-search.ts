import { parseIntegerInput, type PublishedStore } from '@bthwani/api-client';

import {searchText} from '@bthwani/ui/shared/search-text';
import {storeFulfillment} from '@bthwani/api-client';
import {straightLineKm,type NearbyOrigin} from '../locations/nearby-stores';

export type StoreFilters = { method?: 'pickup' | 'delivery'; acceptingNow?: boolean; serviceAreaId?: number; cityId?:number; categoryId?: number };

export function supportsDelivery(store: PublishedStore) {
 return storeFulfillment(store).delivery;
}

export function orderableStoreState(store: {
 acceptingOrders:boolean;pickupEnabled:boolean;deliveryEnabled:boolean;hasDeliveryAreas:boolean;scheduleEnabled:boolean;openNow:boolean;
}) {
 return store.acceptingOrders && (store.pickupEnabled || (store.deliveryEnabled && store.hasDeliveryAreas)) &&
  (!store.scheduleEnabled || store.openNow);
}

export function acceptsOrders(store: PublishedStore) {
 return orderableStoreState({...store,hasDeliveryAreas:store.serviceAreas.length>0});
}

export function searchPublishedStores(stores: PublishedStore[], query: string, filters: StoreFilters = {}) {
 const text = query.trim();
 if (!text && !filters.method && !filters.acceptingNow && filters.serviceAreaId === undefined && filters.cityId===undefined && filters.categoryId === undefined) return stores;
 const terms = searchText(text).split(/\s+/).filter(Boolean);
 if (text && !terms.length) return [];
 const id = parseIntegerInput(text, 1, Number.MAX_SAFE_INTEGER);
 const matches=stores.filter(store => {
  if (filters.categoryId !== undefined && store.categoryId !== filters.categoryId) return false;
  const areas = supportsDelivery(store) ? store.serviceAreas : [];
  if (filters.acceptingNow && !acceptsOrders(store)) return false;
  if (filters.method === 'pickup' && !store.pickupEnabled) return false;
  if (filters.method === 'delivery' && !areas.length) return false;
  if (filters.serviceAreaId !== undefined && !areas.some(area => area.serviceAreaId === filters.serviceAreaId)) return false;
  if (filters.cityId !== undefined && !areas.some(area => area.cityId === filters.cityId)) return false;
  if (!text || store.id === id) return true;
  const fields = [store.name, store.city, store.address ?? '', store.activity, ...areas.flatMap(area => [area.cityName, area.serviceAreaName])].map(searchText);
  return terms.every(term => fields.some(field => field.includes(term)));
 });
 if(!text)return matches;
 const phrase=terms.join(' ');
 function relevance(store:PublishedStore){
  if(store.id===id)return 4;
  const name=searchText(store.name).trim().replace(/\s+/g,' ');
  if(name===phrase)return 3;
  if(name.startsWith(phrase))return 2;
  if(name.includes(phrase))return 1;
  return 0;
 }
 return matches.map(store=>({store,score:relevance(store)}))
  .sort((a,b)=>b.score-a.score||a.store.id-b.store.id).map(({store})=>store);
}

export type StoreOrder='original'|'name'|'available'|'recent'|'nearby';
export const storePageSize=12;
const storeNames=new Intl.Collator('ar',{numeric:true,sensitivity:'base'});
function publicationKey(value:string|undefined){
 return value?`${value.slice(0,19)}.${value.slice(19,-1).replace('.','').padEnd(9,'0')}`:'';
}
export function browsePublishedStores(stores:PublishedStore[],order:StoreOrder,requested:number,origin?:NearbyOrigin|null){
 const ordered=order==='original'?[...stores]:[...stores].sort((a,b)=>{
  if(order==='nearby'&&origin){
   const left=a.discoveryLocation?straightLineKm(origin.point,a.discoveryLocation):Number.POSITIVE_INFINITY;
   const right=b.discoveryLocation?straightLineKm(origin.point,b.discoveryLocation):Number.POSITIVE_INFINITY;
   return left===right?a.id-b.id:left<right?-1:1;
  }
  if(order==='recent'){
   const left=publicationKey(a.publishedAt),right=publicationKey(b.publishedAt);
   return left===right?a.id-b.id:left>right?-1:1;
  }
  return (order==='available'?Number(acceptsOrders(b))-Number(acceptsOrders(a)):0)||
   storeNames.compare(a.name,b.name)||a.id-b.id;
 });
 const pages=Math.max(1,Math.ceil(ordered.length/storePageSize));
 const page=Math.max(0,Math.min(Math.trunc(requested)||0,pages-1));
 return {count:ordered.length,pages,page,items:ordered.slice(page*storePageSize,(page+1)*storePageSize)};
}
