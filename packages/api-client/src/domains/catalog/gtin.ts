import type {ClientContext} from '../../client-context';
import type {Session} from '../identity/contracts';
import {ServiceError} from '../../service-error';
import {record,storeId} from '../../validation/primitives';

import {normalizeGTIN} from './gtin-code';
export {normalizeGTIN} from './gtin-code';

export function gtinOperations({api,headers,bounded}:ClientContext){
 function valid(code:string){return code.length===14&&normalizeGTIN(code)===code;}
 function result(data:unknown){
  if(!record(data)||Object.keys(data).length!==1||typeof data.gtin!=='string'||(data.gtin!==''&&!valid(data.gtin)))throw new ServiceError(503);
  return data.gtin;
 }
 return {
  ownerGTIN:(s:Session,id:number,item:number)=>bounded(async signal=>{
   if(!storeId(id)||!storeId(item))throw new ServiceError(400);
   const r=await api.GET('/stores/{id}/items/{itemId}/gtin',{signal,headers:headers(s),params:{path:{id,itemId:item}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return result(r.data);
  }),
  findOwnerGTIN:(s:Session,id:number,gtin:string)=>bounded(async signal=>{
   if(!storeId(id)||!valid(gtin))throw new ServiceError(400);
   const r=await api.GET('/stores/{id}/gtin/{code}',{signal,headers:headers(s),params:{path:{id,code:gtin}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const d=r.data;
   if(!record(d)||Object.keys(d).length!==1||!Array.isArray(d.itemIds)||!d.itemIds.every(storeId)||
    new Set(d.itemIds).size!==d.itemIds.length)throw new ServiceError(503);
   return d.itemIds as number[];
  })
 };
}
