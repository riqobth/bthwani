import type { ClientContext } from "../../client-context";
import type {CreateCityInput,CreateCustomerAddressInput,CreateServiceAreaInput,CustomerAddress,ServiceArea,UpdateCityInput,UpdateCustomerAddressInput,UpdateServiceAreaInput} from '../geography/contracts';
import type {Offer} from '../catalog/contracts';
import type {Session} from '../identity/contracts';
import type {WeeklyHours} from '../merchants/contracts';
import {canonicalGtin} from "../catalog/gtin-validation";
import { ServiceError } from "../../service-error";
import { parseOffer } from "../catalog/catalog-validation";
import {parseMarketplaceBasketReview} from "../commerce/marketplace-basket-review-validation";
import {
boundedText,
exactRecord,
parseCity,
parseActiveServiceAreas,
parseCustomerAddress,
parseCustomerAddresses,
parseOperatorArea,
revisionPattern,
validateCreateAddressInput,
validateUpdateAddressInput,
} from "../geography/geography-validation";
import { parseAddressBell } from "../geography/address-bell-validation";
import { storeId,trimmedText } from "../../validation/primitives";
import { parsePublished } from "../merchants/stores-validation";
import { validStoreRatingBreakdown } from "./store-rating-validation";
export function discoveryOperations(context: ClientContext) {
  const { api, headers, writeHeaders, bounded } = context;
  function validLookup(id:number,ids:readonly number[]){
    return storeId(id)&&ids.length>0&&ids.length<=50&&ids.every(value=>storeId(value))&&new Set(ids).size===ids.length;
  }
  async function readPublishedStore(id:number,signal:AbortSignal){
    if(!storeId(id))throw new ServiceError(400);
    const r=await api.GET('/public/stores/{id}',{signal,params:{path:{id},query:{
      includeServiceAreas:true,includeDeliverySources:true,includePickupLocations:true,includePublicationTime:true,includeDiscoveryLocation:true,
    }}});
    if(!r.response.ok)throw new ServiceError(r.response.status);
    const store=parsePublished(r.data);
    if(store.id!==id)throw new ServiceError(503);
    return store;
  }
  async function readLookup(id:number,ids:readonly number[],signal:AbortSignal){
    if(!validLookup(id,ids))throw new ServiceError(400);
    const r=await api.GET('/public/stores/{id}/items',{signal,params:{path:{id},
      query:{includePickupStock:true,itemIds:ids.join(',')}}});
    if(!r.response.ok)throw new ServiceError(r.response.status);
    if(!Array.isArray(r.data)||r.data.length>ids.length)throw new ServiceError(503);
    const offers=r.data.map(parseOffer),wanted=new Set(ids);
    if(offers.some((item,index)=>{const prev=offers[index-1];return item.storeId!==id||!wanted.has(item.id)||(prev!==undefined&&item.id<=prev.id);}))
      throw new ServiceError(503);
    return offers;
  }
  return {
    customerAddressBell:(s:Session,id:number)=>bounded(async(signal)=>{
      if(!storeId(id))throw new ServiceError(400);
      const r=await api.GET('/me/addresses/{id}/arrival-bell',{signal,headers:headers(s),params:{path:{id}}});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      return parseAddressBell(r.data,503);
    }),
    updateCustomerAddressBell:(s:Session,id:number,body:import('../geography/contracts').AddressArrivalBell)=>bounded(async(signal)=>{
      if(!storeId(id))throw new ServiceError(400);
      const valid=parseAddressBell(body,400);
      if(BigInt(valid.revision)>=9223372036854775807n)throw new ServiceError(400);
      const r=await api.PUT('/me/addresses/{id}/arrival-bell',{signal,headers:writeHeaders(s),params:{path:{id}},body:valid});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      const saved=parseAddressBell(r.data,503);
      if(saved.revision!==String(BigInt(valid.revision)+1n)||saved.mode!==valid.mode||
       saved.quietStartMinute!==valid.quietStartMinute||saved.quietEndMinute!==valid.quietEndMinute)throw new ServiceError(503);
      return saved;
    }),
    storeRating: (id:number) => bounded(async(signal)=>{
      if(!storeId(id))throw new ServiceError(400);
      const r=await api.GET('/public/stores/{id}/rating',{signal,params:{path:{id}}});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      const v=r.data;
      if(!validStoreRatingBreakdown(v,id))throw new ServiceError(503);
      return v;
    }),
    orderStoreRating:(s:Session,id:number,score?:number)=>bounded(async(signal)=>{
      if(!storeId(id)||(score!==undefined&&(!Number.isInteger(score)||score<1||score>5)))throw new ServiceError(400);
      const params={path:{id}},headers=writeHeaders(s);
      const r=score===undefined?await api.GET('/me/order-store-ratings/{id}',{signal,headers,params}):
       await api.PUT('/me/order-store-ratings/{id}',{signal,headers,params,body:{score}});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      const v=r.data;
      if(!v||v.orderId!==id||!storeId(v.storeId)||(v.score!==null&&(!Number.isInteger(v.score)||v.score<1||v.score>5))||
       (score!==undefined&&v.score!==score))throw new ServiceError(503);
      return v;
    }),
    marketplaceBarcode: (gtin:string,afterId=0) => bounded(async(signal)=>{
      if(canonicalGtin(gtin)!==gtin||!Number.isSafeInteger(afterId)||afterId<0)throw new ServiceError(400);
      const r=await api.GET('/public/marketplace-items',{signal,params:{query:{gtin,afterId}}});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      if(!Array.isArray(r.data)||r.data.length>24)throw new ServiceError(503);
      const offers=r.data.map(parseOffer);
      if(offers.some((offer,index)=>offer.id<=(offers[index-1]?.id??afterId)))throw new ServiceError(503);
      return offers;
    }),
    marketplace: () =>
      bounded(async (signal) => {
        const r = await api.GET("/public/stores", {
          signal,
          params: {
            query: { includeServiceAreas: true, includeDeliverySources: true, includePublicationTime:true,includeDiscoveryLocation:true },
          },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        if (!Array.isArray(r.data)) throw new ServiceError(503);
        const stores = r.data.map(parsePublished);
        if (new Set(stores.map((s) => s.id)).size !== stores.length)
          throw new ServiceError(503);
        return stores;
      }),
    reviewMarketplaceBasket: (id:number,body:import('../../generated/api.generated.ts').components['schemas']['BasketComparisonInput']) => bounded(async(signal)=>{
      if(!storeId(id)||(body.afterStoreId!==undefined&&!storeId(body.afterStoreId))||
       !Array.isArray(body.items)||body.items.length<1||body.items.length>50||
       body.items.some(line=>!storeId(line.itemId)||!Number.isInteger(line.quantity)||line.quantity<1||line.quantity>10000)||
       new Set(body.items.map(line=>line.itemId)).size!==body.items.length)throw new ServiceError(400);
      const r=await api.POST('/public/stores/{id}/basket-marketplace-review',{signal,params:{path:{id}},body});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      if(!r.data)throw new ServiceError(503);
      return parseMarketplaceBasketReview(r.data,id,body);
    }),
    compareMarketplaceBasket: (id:number,body:import('../../generated/api.generated.ts').components['schemas']['BasketComparisonInput']) => bounded(async(signal)=>{
      if(!storeId(id)||(body.afterStoreId!==undefined&&!storeId(body.afterStoreId))||
       !Array.isArray(body.items)||body.items.length<1||body.items.length>50||
       body.items.some(line=>!storeId(line.itemId)||!Number.isInteger(line.quantity)||line.quantity<1||line.quantity>10000)||
       new Set(body.items.map(line=>line.itemId)).size!==body.items.length)throw new ServiceError(400);
      const r=await api.POST('/public/stores/{id}/basket-marketplace-comparison',{signal,params:{path:{id}},body});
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
    previewStoreBudget: (id:number,body:import('../../generated/api.generated.ts').components['schemas']['BudgetPreviewInput']) => bounded(async(signal)=>{
      if(!storeId(id)||! /^[A-Z]{3}$/.test(body.currency)||!Number.isSafeInteger(body.budgetMinor)||body.budgetMinor<0||
       !Array.isArray(body.items)||body.items.length<1||body.items.length>50||
       body.items.some(line=>!storeId(line.itemId)||!Number.isInteger(line.quantity)||line.quantity<1||line.quantity>10000)||
       new Set(body.items.map(line=>line.itemId)).size!==body.items.length)throw new ServiceError(400);
      const r=await api.POST('/public/stores/{id}/basket-budget-preview',{signal,params:{path:{id}},body});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      const v=r.data;
      if(!v||Object.keys(v).length!==4||v.currency!==body.currency||!Number.isSafeInteger(v.subtotalMinor)||v.subtotalMinor<0||
       !Number.isSafeInteger(v.remainingMinor)||!Array.isArray(v.items)||v.items.length!==body.items.length)throw new ServiceError(503);
      let total=0n;
      for(let i=0;i<v.items.length;i++){
       const item=v.items[i],expected=body.items[i];
       if(!item||!expected||Object.keys(item).length!==5||item.itemId!==expected.itemId||item.quantity!==expected.quantity||
        !Number.isSafeInteger(item.priceMinor)||item.priceMinor<0)throw new ServiceError(503);
       trimmedText(item.title,120,503);trimmedText(item.unit,40,503);
       total+=BigInt(item.priceMinor)*BigInt(item.quantity);
      }
      if(total!==BigInt(v.subtotalMinor)||BigInt(body.budgetMinor)-total!==BigInt(v.remainingMinor))throw new ServiceError(503);
      return v;
    }),
    searchStoreOffers: (id:number, query:string) => bounded(async(signal)=>{
      if(!storeId(id)||[...query].length>120)throw new ServiceError(400);
      const r=await api.GET("/public/stores/{id}/items",{signal,params:{path:{id},query:{includePickupStock:true,q:query}}});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      if(!Array.isArray(r.data))throw new ServiceError(503);
      const offers=r.data.map(parseOffer);
      if(offers.some(item=>item.storeId!==id)||new Set(offers.map(item=>item.id)).size!==offers.length)throw new ServiceError(503);
      return offers;
    }),
    browseMarketplaceCategoryOffers: (categoryId:number,offset=0) => bounded(async(signal)=>{
      if(!storeId(categoryId)||!Number.isSafeInteger(offset)||offset<0||offset>1000)throw new ServiceError(400);
      const r=await api.GET('/public/marketplace-category-offers',{signal,params:{query:{categoryId,offset}}});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      if(!Array.isArray(r.data)||r.data.length>24)throw new ServiceError(503);
      return r.data.map(parseOffer);
    }),
    searchMarketplaceOffers: (query:string, offset=0) => bounded(async(signal)=>{
      const trimmed=query.trim();
      if(!trimmed||[...trimmed].length>120||!Number.isSafeInteger(offset)||offset<0||offset>1000)throw new ServiceError(400);
      const r=await api.GET("/public/marketplace-offers",{signal,params:{query:{q:trimmed,offset}}});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      if(!Array.isArray(r.data)||r.data.length>24)throw new ServiceError(503);
      return r.data.map(parseOffer);
    }),
    cataloguePage: (id:number,afterId:number) => bounded(async(signal)=>{
      if(!storeId(id)||!Number.isSafeInteger(afterId)||afterId<0)throw new ServiceError(400);
      const r=await api.GET('/public/stores/{id}/items',{signal,params:{path:{id},query:{includePickupStock:true,afterId}}});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      if(!Array.isArray(r.data)||r.data.length>24)throw new ServiceError(503);
      const offers=r.data.map(parseOffer);
      if(offers.some((item,index)=>item.storeId!==id||item.id<=(offers[index-1]?.id??afterId)))throw new ServiceError(503);
      return offers;
    }),
    relatedCataloguePage: (id:number,anchor:number,afterId=0) => bounded(async(signal)=>{
      if(!storeId(id)||!storeId(anchor)||!Number.isSafeInteger(afterId)||afterId<0)throw new ServiceError(400);
      const r=await api.GET('/public/stores/{id}/items',{signal,params:{path:{id},
        query:{includePickupStock:true,relatedTo:anchor,afterId}}});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      if(!Array.isArray(r.data)||r.data.length>24)throw new ServiceError(503);
      const offers=r.data.map(parseOffer);
      if((afterId===0?!offers.some(offer=>offer.id===anchor):offers.some(offer=>offer.id===anchor))||
        offers.some((offer,index)=>offer.storeId!==id||offer.id<=(offers[index-1]?.id??afterId)))
        throw new ServiceError(503);
      return offers;
    }),
    catalogueLookup: (id:number,ids:readonly number[]) => bounded(signal=>readLookup(id,ids,signal)),
    publicStore: (id:number)=>bounded(signal=>readPublishedStore(id,signal)),
    shop: (id: number, paged=false, ids?:readonly number[]) =>
      bounded(async (signal) => {
        if (!storeId(id)||(ids!==undefined&&!validLookup(id,ids))) throw new ServiceError(400);
        const params = { path: { id } };
        const [store, items] = await Promise.all([
          readPublishedStore(id,signal),
          ids!==undefined?readLookup(id,ids,signal):api.GET("/public/stores/{id}/items", {
            signal,
            params: { ...params, query: { includePickupStock: true, ...(paged?{afterId:0}:{}) } },
          }),
        ]);
        let offers:Offer[];
        if(Array.isArray(items))offers=items;
        else{
          if(!items.response.ok)throw new ServiceError(items.response.status);
          if(!Array.isArray(items.data))throw new ServiceError(503);
          offers=items.data.map(parseOffer);
        }
        if (
          offers.some((i) => i.storeId !== id) ||
          new Set(offers.map((i) => i.id)).size !== offers.length ||
          (ids===undefined&&paged && (offers.length>24 || offers.some((item,index)=>{const prev=offers[index-1];return prev!==undefined&&item.id<=prev.id;})))
        )
          throw new ServiceError(503);
        return { store, offers };
      }),
    listActiveServiceAreas: () =>
      bounded(async (signal) => {
        const r = await api.GET("/public/service-areas", { signal });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseActiveServiceAreas(r.data);
      }),
    listCityOperatingHours: () =>
      bounded(async (signal) => {
        const r = await api.GET("/public/city-hours", { signal });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        if (!Array.isArray(r.data)) throw new ServiceError(503);
        return r.data;
      }),
    setCityOperatingHours: (
      s: Session,
      cityId: number,
      body: {
        scheduleEnabled: boolean;
        weeklyHours: WeeklyHours;
        expectedRevision?: string;
      },
    ) =>
      bounded(async (signal) => {
        if (!storeId(cityId)) throw new ServiceError(400);
        const r = await api.PUT("/operator/cities/{cityId}/hours", {
          signal,
          headers: headers(s),
          params: { path: { cityId } },
          body,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        if (!r.data) throw new ServiceError(503);
        return r.data;
      }),
    operatorServiceAreas: (s: Session) =>
      bounded(async (signal) => {
        const r = await api.GET("/operator/service-areas", {
          signal,
          headers: headers(s),
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        if (!Array.isArray(r.data)) throw new ServiceError(503);
        return r.data.map(parseOperatorArea);
      }),
    createCity: (s: Session, body: CreateCityInput) =>
      bounded(async (signal) => {
        if (
          !boundedText(body.name, 100) ||
          typeof body.countryCode !== "string" ||
          !/^[A-Z]{2}$/.test(body.countryCode)
        )
          throw new ServiceError(400);
        const r = await api.POST("/operator/cities", {
          signal,
          headers: headers(s),
          body,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const saved = parseCity(r.data);
        if (saved.name !== body.name || saved.countryCode !== body.countryCode)
          throw new ServiceError(503);
        return saved;
      }),
    updateCity: (s: Session, id: number, body: UpdateCityInput) =>
      bounded(async (signal) => {
        if (
          !storeId(id) ||
          !boundedText(body.name, 100) ||
          typeof body.countryCode !== "string" ||
          !/^[A-Z]{2}$/.test(body.countryCode) ||
          typeof body.active !== "boolean" ||
          !/^[1-9][0-9]{0,18}$/.test(body.revision)
        )
          throw new ServiceError(400);
        const r = await api.PUT("/operator/cities/{id}", {
          signal,
          headers: headers(s),
          params: { path: { id } },
          body,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const v = parseCity(r.data, id);
        if (
          v.name !== body.name ||
          v.countryCode !== body.countryCode ||
          v.active !== body.active ||
          v.revision === body.revision
        )
          throw new ServiceError(503);
        return v;
      }),
    createServiceArea: (
      s: Session,
      cityId: number,
      body: CreateServiceAreaInput,
    ) =>
      bounded(async (signal) => {
        if (!storeId(cityId) || !boundedText(body.name, 100))
          throw new ServiceError(400);
        const r = await api.POST("/operator/cities/{cityId}/service-areas", {
          signal,
          headers: headers(s),
          params: { path: { cityId } },
          body,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const v = r.data;
        if (
          !exactRecord(v, ["id", "cityId", "name", "active", "revision"]) ||
          !Number.isSafeInteger(v.id) ||
          v.id < 1 ||
          v.cityId !== cityId ||
          v.name !== body.name ||
          v.active !== true ||
          typeof v.revision !== "string" ||
          !revisionPattern.test(v.revision)
        )
          throw new ServiceError(503);
        return v as unknown as ServiceArea;
      }),
    updateServiceArea: (s: Session, id: number, body: UpdateServiceAreaInput) =>
      bounded(async (signal) => {
        if (
          !storeId(id) ||
          !boundedText(body.name, 100) ||
          typeof body.active !== "boolean" ||
          !/^[1-9][0-9]{0,18}$/.test(body.revision)
        )
          throw new ServiceError(400);
        const r = await api.PUT("/operator/service-areas/{id}", {
          signal,
          headers: headers(s),
          params: { path: { id } },
          body,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const v = r.data;
        if (
          !exactRecord(v, ["id", "cityId", "name", "active", "revision"]) ||
          v.id !== id ||
          !Number.isSafeInteger(v.cityId) ||
          Number(v.cityId) < 1 ||
          v.name !== body.name ||
          v.active !== body.active ||
          typeof v.revision !== "string" ||
          !revisionPattern.test(v.revision) ||
          v.revision === body.revision
        )
          throw new ServiceError(503);
        return v as unknown as ServiceArea;
      }),
    customerAddresses: (s: Session): Promise<CustomerAddress[]> =>
      bounded(async (signal) => {
        const r = await api.GET("/me/addresses", {
          signal,
          headers: headers(s),
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseCustomerAddresses(r.data);
      }),
    createCustomerAddress: (
      s: Session,
      body: CreateCustomerAddressInput,
    ): Promise<CustomerAddress> =>
      bounded(async (signal) => {
        const valid = validateCreateAddressInput(body);
        const r = await api.POST("/me/addresses", {
          signal,
          headers: writeHeaders(s),
          body: valid,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseCustomerAddress(r.data);
      }),
    updateCustomerAddress: (
      s: Session,
      id: number,
      body: UpdateCustomerAddressInput,
    ): Promise<CustomerAddress> =>
      bounded(async (signal) => {
        if (!storeId(id)) throw new ServiceError(400);
        const valid = validateUpdateAddressInput(body);
        const r = await api.PUT("/me/addresses/{id}", {
          signal,
          headers: writeHeaders(s),
          params: { path: { id } },
          body: valid,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const saved = parseCustomerAddress(r.data);
        if (
          saved.id !== id ||
          saved.revision !== String(BigInt(valid.revision) + BigInt(1))
        )
          throw new ServiceError(503);
        return saved;
      }),
    deleteCustomerAddress: (
      s: Session,
      id: number,
      revision: string,
    ): Promise<void> =>
      bounded(async (signal) => {
        if (
          !storeId(id) ||
          typeof revision !== "string" ||
          !/^[1-9][0-9]{0,18}$/.test(revision)
        )
          throw new ServiceError(400);
        const r = await api.DELETE("/me/addresses/{id}", {
          signal,
          headers: writeHeaders(s),
          params: { path: { id }, query: { revision } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
      }),
  };
}
