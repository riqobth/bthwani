import {formatMoney,type DiscoveryOffer} from '@bthwani/api-client';

export function discoveryOfferDetails(offer:DiscoveryOffer){
 if('itemId' in offer){
  const unit=offer.kind==='mass'?'كغ':offer.kind==='volume'?'لتر':'متر';
  return {
   id:offer.itemId,
   measured:true,
   unit,
   price:`${formatMoney(offer.rateMinor,offer.currency)} لكل 1 ${unit}`,
  };
 }
 return {
  id:offer.id,
  measured:false,
  unit:offer.unit,
  price:formatMoney(offer.priceMinor,offer.currency),
 };
}
