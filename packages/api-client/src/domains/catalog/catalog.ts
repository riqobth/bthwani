import {isValidWeeklyHours,sameWeeklyHours} from '../merchants/stores-validation';
import type { ClientContext } from "../../client-context";
import type {UpdateCatalogItemInput,OfferPurchaseLimit,OfferPurchaseLimitInput,OfferHours,OfferHoursInput} from './contracts';
import type {Session} from '../identity/contracts';
import { ServiceError } from "../../service-error";
import { parseCatalogItem, parseCatalogItems, validateCatalogInput } from "./catalog-validation";
import { record,trimmedText, storeId } from "../../validation/primitives";

function parsePurchaseLimit(value:unknown,id:number,itemId:number):OfferPurchaseLimit{
 if(!record(value)||Object.keys(value).length!==5||value.storeId!==id||value.itemId!==itemId||
  (value.limit!==null&&(!Number.isInteger(value.limit)||Number(value.limit)<1||Number(value.limit)>2147483647))||
  typeof value.revision!=='string'||!/^[1-9][0-9]{0,18}$/.test(value.revision))throw new ServiceError(503);
 return {storeId:id,itemId,limit:value.limit as number|null,revision:value.revision,unit:trimmedText(value.unit,40,503)};
}
function parseOfferHours(value:unknown,id:number,itemId:number):OfferHours{
 if(!record(value)||Object.keys(value).length!==4||value.storeId!==id||value.itemId!==itemId||
  typeof value.revision!=='string'||!/^[1-9][0-9]{0,18}$/.test(value.revision)||
  (value.orderingHours!==null&&!isValidWeeklyHours(value.orderingHours)))throw new ServiceError(503);
 return {storeId:id,itemId,revision:value.revision,orderingHours:value.orderingHours as OfferHours['orderingHours']};
}
export function catalogOperations({ api, headers, writeHeaders, bounded }: ClientContext) {
  return {
    offerHours:(s:Session,id:number,itemId:number)=>bounded(async(signal)=>{
      if(!storeId(id)||!storeId(itemId))throw new ServiceError(400);
      const r=await api.GET("/stores/{id}/items/{itemId}/hours",{signal,headers:headers(s),params:{path:{id,itemId}}});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      return parseOfferHours(r.data,id,itemId);
    }),
    setOfferHours:(s:Session,id:number,itemId:number,body:OfferHoursInput)=>bounded(async(signal)=>{
      if(!storeId(id)||!storeId(itemId)||!/^[1-9][0-9]{0,18}$/.test(body.revision)||
       (body.orderingHours!==null&&!isValidWeeklyHours(body.orderingHours)))throw new ServiceError(400);
      const r=await api.PUT("/stores/{id}/items/{itemId}/hours",{signal,headers:writeHeaders(s),params:{path:{id,itemId}},body});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      const result=parseOfferHours(r.data,id,itemId);
      if(result.orderingHours===null||body.orderingHours===null){
       if(result.orderingHours!==body.orderingHours)throw new ServiceError(503);
      }else if(!sameWeeklyHours(result.orderingHours,body.orderingHours))throw new ServiceError(503);
      return result;
    }),
    offerPurchaseLimit:(s:Session,id:number,itemId:number)=>bounded(async(signal)=>{
      if(!storeId(id)||!storeId(itemId))throw new ServiceError(400);
      const r=await api.GET("/stores/{id}/items/{itemId}/purchase-limit",{signal,headers:headers(s),params:{path:{id,itemId}}});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      return parsePurchaseLimit(r.data,id,itemId);
    }),
    setOfferPurchaseLimit:(s:Session,id:number,itemId:number,body:OfferPurchaseLimitInput)=>bounded(async(signal)=>{
      if(!storeId(id)||!storeId(itemId)||!(/^[1-9][0-9]{0,18}$/).test(body.revision)||
       (body.limit!==null&&(!Number.isInteger(body.limit)||body.limit<1||body.limit>2147483647)))throw new ServiceError(400);
      const r=await api.PUT("/stores/{id}/items/{itemId}/purchase-limit",{signal,headers:writeHeaders(s),params:{path:{id,itemId}},body});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      const result=parsePurchaseLimit(r.data,id,itemId);
      if(result.limit!==body.limit)throw new ServiceError(503);
      return result;
    }),
    items: (s: Session, id: number) =>
      bounded(async (signal) => {
        if (!storeId(id)) throw new ServiceError(400);
        const r = await api.GET("/stores/{id}/items", {
          signal,
          headers: headers(s),
          params: { path: { id } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const rows = parseCatalogItems(r.data);
        if (rows.some((item) => item.storeId !== id)) throw new ServiceError(503);
        return rows;
      }),
    updateItem: (s: Session, id: number, itemId: number, body: UpdateCatalogItemInput) =>
      bounded(async (signal) => {
        if (!storeId(id) || !storeId(itemId)) throw new ServiceError(400);
        validateCatalogInput(body);
        const r = await api.PUT("/stores/{id}/items/{itemId}", {
          signal,
          headers: writeHeaders(s),
          params: { path: { id, itemId } },
          body,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const saved = parseCatalogItem(r.data);
        if (
          saved.id !== itemId ||
          saved.storeId !== id ||
          saved.revision === body.revision ||
          saved.priceMinor !== body.priceMinor ||
          saved.currency !== body.currency ||
          saved.available !== body.available
        )
          throw new ServiceError(503);
        return saved;
      }),
  };
}
