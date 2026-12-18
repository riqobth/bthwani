import {parseIntegerInput,type Offer} from '@bthwani/api-client';
import {searchText} from '../../search-text';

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

export type OfferOrder='original'|'name'|'price';
export const offerPageSize=24;
const names=new Intl.Collator('ar',{numeric:true,sensitivity:'base'});
export function browseStoreOffers(offers:Offer[],query:string,order:OfferOrder,requested:number){
 const matches=searchStoreOffers(offers,query);
 const ordered=order==='original'?[...matches]:[...matches].sort((a,b)=>{
  const difference=order==='name'?names.compare(a.title,b.title):
   a.currency.localeCompare(b.currency,'en')||a.priceMinor-b.priceMinor;
  return difference||a.id-b.id;
 });
 const pages=Math.max(1,Math.ceil(ordered.length/offerPageSize));
 const page=Math.max(0,Math.min(Math.trunc(requested)||0,pages-1));
 return {count:ordered.length,pages,page,items:ordered.slice(page*offerPageSize,(page+1)*offerPageSize)};
}
