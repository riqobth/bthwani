import type {ClientContext} from '../client-context';
import type {Session} from '../contracts';
import {ServiceError} from '../service-error';
import {record,storeId,trimmedText} from '../validation/primitives';

export type FavoriteStore={storeId:number;saved:boolean};
export type FavoriteStoreSummary={storeId:number;name:string};
export type FavoriteStorePage={items:FavoriteStoreSummary[];more:boolean};
export function favoriteOperations({api,writeHeaders,bounded}:ClientContext){
 function id(v:number){if(!storeId(v))throw new ServiceError(400)}
 function parse(v:unknown,target:number):FavoriteStore{
  if(!record(v)||Object.keys(v).length!==2||v.storeId!==target||typeof v.saved!=='boolean')throw new ServiceError(503);
  return {storeId:target,saved:v.saved};
 }
 return {
  favoriteStores:(s:Session,before?:number)=>bounded(async(signal):Promise<FavoriteStorePage>=>{
   if(before!==undefined)id(before);
   const r=await api.GET('/me/favorite-stores',{signal,headers:writeHeaders(s),params:{query:before===undefined?{}:{before}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const v:unknown=r.data;
   if(!record(v)||Object.keys(v).length!==2||!Array.isArray(v.items)||v.items.length>50||typeof v.more!=='boolean'||(v.more&&v.items.length!==50))throw new ServiceError(503);
   const items=v.items.map((x:unknown):FavoriteStoreSummary=>{
    if(!record(x)||Object.keys(x).length!==2||!storeId(x.storeId))throw new ServiceError(503);
    return {storeId:x.storeId,name:trimmedText(x.name,100,503)};
   });
   if(items.some((x,i)=>(before!==undefined&&x.storeId>=before)||(i>0&&(items[i-1]?.storeId??0)<=x.storeId)))throw new ServiceError(503);
   return {items,more:v.more};
  }),
  favoriteStore:(s:Session,target:number)=>bounded(async(signal)=>{
   id(target);const r=await api.GET('/me/favorite-stores/{id}',{signal,headers:writeHeaders(s),params:{path:{id:target}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);return parse(r.data,target);
  }),
  setFavoriteStore:(s:Session,target:number,saved:boolean)=>bounded(async(signal)=>{
   id(target);const opts={signal,headers:writeHeaders(s),params:{path:{id:target}}};
   const r=saved?await api.PUT('/me/favorite-stores/{id}',opts):await api.DELETE('/me/favorite-stores/{id}',opts);
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const result=parse(r.data,target);if(result.saved!==saved)throw new ServiceError(503);return result;
  })
 };
}
