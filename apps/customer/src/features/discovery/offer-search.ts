import {parseIntegerInput,categoryIsWithin,productCategoryTree,type PublicProductCategory,type Offer} from '@bthwani/api-client';
import {searchText} from '@bthwani/ui/shared/search-text';

export function searchStoreOffers(offers:Offer[],query:string):Offer[]{
 const text=query.trim();
 if(!text)return offers;
 const terms=searchText(text).split(/\s+/).filter(Boolean);
 if(!terms.length)return [];
 const id=parseIntegerInput(text,1,Number.MAX_SAFE_INTEGER);
 return offers.filter(offer=>{
  if(offer.id===id)return true;
  const category=offer.category;
  const fields=[offer.title,offer.unit,...(category?[category.nameAr,category.nameEn,...category.aliases]:[])].map(searchText);
  return terms.every(term=>fields.some(field=>field.includes(term)));
 });
}

export function storeProductCategories(offers:Offer[],categories:PublicProductCategory[]){
 const used=new Set(offers.flatMap(offer=>offer.category?[offer.category.id]:[]));
 return productCategoryTree(categories).filter(({category})=>
  [...used].some(id=>categoryIsWithin(id,category.id,categories)));
}

export function filterProductCategory(offers:Offer[],categoryId:number|null,categories:PublicProductCategory[]=[]):Offer[]{
 if(categoryId===null)return offers;
 return offers.filter(offer=>!!offer.category&&
  (offer.category.id===categoryId||categoryIsWithin(offer.category.id,categoryId,categories)));
}

export type OfferOrder='original'|'name'|'price'|'comparison';
export const offerPageSize=24;
const names=new Intl.Collator('ar',{numeric:true,sensitivity:'base'});
export function browseStoreOffers(offers:Offer[],query:string,order:OfferOrder,requested:number){
 const matches=searchStoreOffers(offers,query);
 const ordered=order==='original'?[...matches]:[...matches].sort((a,b)=>{
  let difference:number;
  if(order==='name')difference=names.compare(a.title,b.title);
  else if(order==='comparison'){
   const x=a.comparisonPrice,y=b.comparisonPrice;
   if(!x||!y)difference=Number(!x)-Number(!y);
   else difference=a.currency.localeCompare(b.currency,'en')||
    x.kind.localeCompare(y.kind,'en')||x.priceMinor-y.priceMinor;
  }else difference=a.currency.localeCompare(b.currency,'en')||a.priceMinor-b.priceMinor;
  return difference||a.id-b.id;
 });
 const pages=Math.max(1,Math.ceil(ordered.length/offerPageSize));
 const page=Math.max(0,Math.min(Math.trunc(requested)||0,pages-1));
 return {count:ordered.length,pages,page,items:ordered.slice(page*offerPageSize,(page+1)*offerPageSize)};
}
