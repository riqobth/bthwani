import type {ClientContext} from '../client-context';
import type {Session} from '../contracts';
import {ServiceError} from '../service-error';
import {record,storeId} from '../validation/primitives';

// GTIN-8, UPC-A, EAN-13 and GTIN-14 share a check digit after left padding.
export function normalizeGTIN(raw:string):string|null {
 const value=raw.trim();
 if(!/^(?:[0-9]{8}|[0-9]{12}|[0-9]{13}|[0-9]{14})$/.test(value))return null;
 const code=value.padStart(14,'0');
 if(/^0+$/.test(code))return null;
 let sum=0;
 for(let i=0;i<14;i++)sum+=Number(code[i])*(i%2===0?3:1);
 return sum%10===0?code:null;
}
export function gtinOperations({api,headers,writeHeaders,bounded}:ClientContext){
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
  setOwnerGTIN:(s:Session,id:number,item:number,expected:string,gtin:string)=>bounded(async signal=>{
   if(!storeId(id)||!storeId(item)||(expected!==''&&!valid(expected))||(gtin!==''&&!valid(gtin)))throw new ServiceError(400);
   const r=await api.PUT('/stores/{id}/items/{itemId}/gtin',{signal,headers:writeHeaders(s),params:{path:{id,itemId:item}},body:{expected,gtin}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   if(result(r.data)!==gtin)throw new ServiceError(503);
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
