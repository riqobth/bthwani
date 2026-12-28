import type {ClientContext} from '../../client-context';
import {ServiceError} from '../../service-error';
import {storeId,trimmedText} from '../../validation/primitives';
import {parseOffer} from '../catalog/catalog-validation';
import {parseBasketReview} from './basket-review-validation';

export function basketComparisonOperations(context:ClientContext){
 const {api,bounded}=context;
 return {
    reviewBasket: (id:number,body:import('../../generated/api.generated.ts').components['schemas']['BasketComparisonInput']) => bounded(async(signal)=>{
      if(!storeId(id)||(body.afterStoreId!==undefined&&!storeId(body.afterStoreId))||
       !Array.isArray(body.items)||body.items.length<1||body.items.length>50||
       body.items.some(line=>!storeId(line.itemId)||!Number.isInteger(line.quantity)||line.quantity<1||line.quantity>10000)||
       new Set(body.items.map(line=>line.itemId)).size!==body.items.length)throw new ServiceError(400);
      const r=await api.POST('/public/stores/{id}/basket-review',{signal,params:{path:{id}},body});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      if(!r.data)throw new ServiceError(503);
      return parseBasketReview(r.data,id,body);
    }),
    compareBasket: (id:number,body:import('../../generated/api.generated.ts').components['schemas']['BasketComparisonInput']) => bounded(async(signal)=>{
      if(!storeId(id)||(body.afterStoreId!==undefined&&!storeId(body.afterStoreId))||
       !Array.isArray(body.items)||body.items.length<1||body.items.length>50||
       body.items.some(line=>!storeId(line.itemId)||!Number.isInteger(line.quantity)||line.quantity<1||line.quantity>10000)||
       new Set(body.items.map(line=>line.itemId)).size!==body.items.length)throw new ServiceError(400);
      const r=await api.POST('/public/stores/{id}/basket-comparison',{signal,params:{path:{id}},body});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      const v=r.data;
      if(!v||!Array.isArray(v.source)||v.source.length!==body.items.length||!Array.isArray(v.stores)||v.stores.length>24||
       !Number.isSafeInteger(v.sourceSubtotalMinor)||v.sourceSubtotalMinor<0||
       (v.nextAfter!==null&&(!storeId(v.nextAfter)||v.nextAfter<=(body.afterStoreId??0))))throw new ServiceError(503);
      const source=v.source.map(parseOffer),quantities=new Map(body.items.map(line=>[line.itemId,line.quantity]));
      const originals=new Map(source.map(offer=>[offer.id,offer]));
      if(originals.size!==source.length)throw new ServiceError(503);
      let total=0n;
      for(const offer of source){
       const qty=quantities.get(offer.id);
       if(!qty||offer.storeId!==id||offer.currency!==v.currency||offer.stockQty<qty)throw new ServiceError(503);
       total+=BigInt(offer.priceMinor)*BigInt(qty);
      }
      if(total!==BigInt(v.sourceSubtotalMinor))throw new ServiceError(503);
      let previous=body.afterStoreId??0;
      const stores=v.stores.map(store=>{
       if(!storeId(store.storeId)||store.storeId===id||store.storeId<=previous||
        !Array.isArray(store.items)||store.items.length!==source.length||!Number.isSafeInteger(store.subtotalMinor)||store.subtotalMinor<0)
         throw new ServiceError(503);
       previous=store.storeId;
       trimmedText(store.storeName,120,503);
       const seen=new Set<number>(),targets=new Set<number>();let subtotal=0n;
       const items=store.items.map(item=>{
        const original=originals.get(item.sourceItemId),qty=quantities.get(item.sourceItemId),offer=parseOffer(item.offer);
        if(!original||!qty||seen.has(item.sourceItemId)||targets.has(offer.id)||offer.storeId!==store.storeId||
         offer.unit!==original.unit||offer.currency!==v.currency||offer.stockQty<qty)throw new ServiceError(503);
        seen.add(item.sourceItemId);targets.add(offer.id);subtotal+=BigInt(offer.priceMinor)*BigInt(qty);
        return {...item,offer};
       });
       if(subtotal!==BigInt(store.subtotalMinor))throw new ServiceError(503);
       return {...store,items};
      });
      if(v.nextAfter!==null&&v.nextAfter<previous)throw new ServiceError(503);
      return {...v,source,stores};
    }),
 };
}
