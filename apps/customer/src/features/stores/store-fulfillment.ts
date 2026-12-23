import type {PublishedStore} from '@bthwani/api-client';

export function storeFulfillment(store: PublishedStore) {
 const delivery=store.deliveryEnabled&&store.serviceAreas.length>0;
 return {
  pickup:store.pickupEnabled,
  delivery,
  deliveryReason:!store.deliveryEnabled?'disabled' as const:!store.serviceAreas.length?'no-areas' as const:null,
  storeDelivery:delivery&&store.storeDeliveryEnabled,
  platformDelivery:delivery&&store.platformDeliveryEnabled,
 };
}
