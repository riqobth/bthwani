import type { Offer,PublishedStore } from '@bthwani/api-client';
import { reviewCart,type Cart,type StoreCarts } from '../cart/cart';
import { acceptsOrders } from '../discovery/stores/store-search';

export function basketPage(carts:StoreCarts,requested:number){
 const entries=Object.entries(carts).filter(([,cart])=>Object.keys(cart).length>0);
 const pages=Math.max(1,Math.ceil(entries.length/3));
 const page=Math.max(0,Math.min(pages-1,requested));
 return {page,pages,count:entries.length,entries:entries.slice(page*3,page*3+3)};
}

export function inspectBasket(store:PublishedStore,offers:Offer[],cart:Cart){
 const summary=reviewCart(cart,offers);
 if(!summary.valid||summary.total===null||!summary.currency)return {kind:'changed'} as const;
 if(!acceptsOrders(store))return {kind:'closed'} as const;
 if(summary.total===0&&!store.pickupEnabled)return {kind:'pickup-required'} as const;
 return {kind:'reviewed',total:summary.total,currency:summary.currency} as const;
}
