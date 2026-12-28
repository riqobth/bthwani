import type {components} from '../../generated/api.generated.ts';
import {ServiceError} from '../../service-error';
import {parseOffer} from '../catalog/catalog-validation';
import {storeId,trimmedText} from '../../validation/primitives';

type Input=components['schemas']['BasketComparisonInput'];
type Review=components['schemas']['MarketplaceBasketReview'];

export function parseMarketplaceBasketReview(value:Review,id:number,input:Input):Review {
 const fail=():never=>{throw new ServiceError(503)};
 if(!value||Object.keys(value).length!==6||!Array.isArray(value.source)||
  value.source.length!==input.items.length||!Array.isArray(value.unidentifiedSourceIds)||
  !Array.isArray(value.stores)||value.stores.length>24||!Number.isSafeInteger(value.sourceSubtotalMinor)||
  value.sourceSubtotalMinor<0||!/^[A-Z]{3}$/.test(value.currency))return fail();
 const source=value.source.map(parseOffer),originals=new Map(source.map(item=>[item.id,item]));
 const quantities=new Map(input.items.map(item=>[item.itemId,item.quantity]));
 if(originals.size!==source.length)return fail();
 let total=0n;
 for(const item of source){
  const qty=quantities.get(item.id);
  if(!qty||item.storeId!==id||item.currency!==value.currency||item.stockQty<qty)return fail();
  total+=BigInt(item.priceMinor)*BigInt(qty);
 }
 if(total!==BigInt(value.sourceSubtotalMinor))return fail();
 const unidentified=new Set(value.unidentifiedSourceIds);
 if(unidentified.size!==value.unidentifiedSourceIds.length||
  [...unidentified].some(item=>!originals.has(item)))return fail();
 let previous=input.afterStoreId??0;
 const stores=value.stores.map(store=>{
  if(!storeId(store.storeId)||store.storeId===id||store.storeId<=previous||
   !Array.isArray(store.items)||store.items.length!==source.length)return fail();
  previous=store.storeId;trimmedText(store.storeName,120,503);
  const seen=new Set<number>(),targets=new Set<number>();let subtotal=0n,matched=0;
  const items=store.items.map(line=>{
   const original=originals.get(line.sourceItemId),qty=quantities.get(line.sourceItemId);
   if(!original||!qty||seen.has(line.sourceItemId)||
    (line.status==='unidentified')!==unidentified.has(line.sourceItemId))return fail();
   seen.add(line.sourceItemId);
   if(line.status==='unidentified'||line.status==='missing'||line.status==='ambiguous'){
    if(line.offer!==null)return fail();
    return line;
   }
   if(!['matched','incompatible','insufficient'].includes(line.status)||!line.offer)return fail();
   const offer=parseOffer(line.offer);
   if(offer.storeId!==store.storeId||targets.has(offer.id)||offer.stockQty<=0)return fail();
   targets.add(offer.id);
   const status=offer.unit!==original.unit||offer.currency!==value.currency?'incompatible':
    offer.stockQty<qty?'insufficient':'matched';
   if(line.status!==status)return fail();
   if(status==='matched'){subtotal+=BigInt(offer.priceMinor)*BigInt(qty);matched++}
   return {...line,offer};
  });
  const known=matched?subtotal:null,complete=matched===source.length?subtotal:null;
  if((known===null?store.matchedSubtotalMinor!==null:
    typeof store.matchedSubtotalMinor!=='number'||!Number.isSafeInteger(store.matchedSubtotalMinor)||BigInt(store.matchedSubtotalMinor)!==known)||
   (complete===null?store.subtotalMinor!==null:
    typeof store.subtotalMinor!=='number'||!Number.isSafeInteger(store.subtotalMinor)||BigInt(store.subtotalMinor)!==complete))return fail();
  return {...store,items};
 });
 if(value.nextAfter!==null&&(!storeId(value.nextAfter)||stores.length!==24||
  value.nextAfter!==previous||value.nextAfter<=(input.afterStoreId??0)))return fail();
 return {...value,source,stores};
}
