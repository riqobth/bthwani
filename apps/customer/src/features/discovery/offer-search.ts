import {parseIntegerInput,type Offer} from '@bthwani/api-client';
import {searchText} from './store-search';

export function searchStoreOffers(offers:Offer[],query:string):Offer[]{
 const text=query.trim();
 if(!text)return offers;
 const terms=searchText(text).split(/\s+/).filter(Boolean);
 if(!terms.length)return [];
 const id=parseIntegerInput(text,1,Number.MAX_SAFE_INTEGER);
 return offers.filter(offer=>{
  if(offer.id===id)return true;
  const fields=[offer.title,offer.unit].map(searchText);
  return terms.every(term=>fields.some(field=>field.includes(term)));
 });
}
