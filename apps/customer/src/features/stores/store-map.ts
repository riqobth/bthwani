import type {PublishedStore} from '@bthwani/api-client';

export function storeMapUrl(store:Pick<PublishedStore,'discoveryLocation'|'address'|'city'>):string{
 const point=store.discoveryLocation;
 const query=point?`${point.latitude},${point.longitude}`:[store.address,store.city].filter(Boolean).join('، ');
 return 'https://www.google.com/maps/search/?api=1&query='+encodeURIComponent(query);
}
