import type {HandoverMethod} from '../commerce/contracts';
import type {PublishedStore} from '../merchants/contracts';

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

export function availableHandover(store:PublishedStore,method:HandoverMethod):HandoverMethod{
 const options=storeFulfillment(store);
 const delivery=options.delivery&&(options.platformDelivery||options.storeDelivery);
 if(method==='delivery'&&!delivery&&options.pickup)return 'pickup';
 if(method==='pickup'&&!options.pickup&&delivery)return 'delivery';
 return method;
}
