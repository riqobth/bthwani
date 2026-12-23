import type { Offer } from '@bthwani/api-client';

// Compare only the current page, within the same currency and sale unit.
export function lowestBarcodePrices(offers: Offer[], quantity: number | null): Set<number> {
 const best=new Set<number>();
 if(quantity===null||!Number.isSafeInteger(quantity)||quantity<1||quantity>10000)return best;
 const groups=new Map<string,Offer[]>();
 for(const offer of offers){
  if(offer.stockQty<quantity||!Number.isSafeInteger(offer.priceMinor)||offer.priceMinor<0)continue;
  const key=JSON.stringify([offer.currency,offer.unit]);
  const group=groups.get(key)??[];group.push(offer);groups.set(key,group);
 }
 for(const group of groups.values()){
  if(new Set(group.map(offer=>offer.storeId)).size<2)continue;
  const minimum=Math.min(...group.map(offer=>offer.priceMinor));
  for(const offer of group)if(offer.priceMinor===minimum)best.add(offer.id);
 }
 return best;
}
