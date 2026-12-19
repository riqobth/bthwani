import type { ClientContext } from '../client-context';
import type { Session } from '../contracts';
import { ServiceError } from '../service-error';
import { record, storeId } from '../validation/primitives';

const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
export function liveLocationOperations({api,headers,bounded}:ClientContext) {
 const valid = (id:number,key:string) => storeId(id)&&uuid.test(key)&&key!=='00000000-0000-0000-0000-000000000000';
 function state(data:unknown,expected:string) {
  if(!record(data)||Object.keys(data).length!==1||data.state!==expected)throw new ServiceError(503);
 }
 return {
  startLiveLocation:(s:Session,id:number,sessionId:string)=>bounded(async signal=>{
   if(!valid(id,sessionId))throw new ServiceError(400);
   const r=await api.POST('/delivery-locations/{id}',{signal,headers:headers(s),params:{path:{id}},body:{sessionId}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   state(r.data,'started');
  }),
  writeLiveLocation:(s:Session,id:number,sessionId:string,latitude:number,longitude:number)=>bounded(async signal=>{
   if(!valid(id,sessionId)||!Number.isFinite(latitude)||!Number.isFinite(longitude)||Math.abs(latitude)>90||Math.abs(longitude)>180)throw new ServiceError(400);
   const r=await api.PUT('/delivery-locations/{id}',{signal,headers:headers(s),params:{path:{id}},body:{sessionId,latitude,longitude}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   state(r.data,'saved');
  }),
  clearLiveLocation:(s:Session,id:number,sessionId?:string)=>bounded(async signal=>{
   if(!storeId(id)||sessionId!==undefined&&!valid(id,sessionId))throw new ServiceError(400);
   const r=await api.DELETE('/delivery-locations/{id}',{signal,headers:headers(s),params:{path:{id},query:{sessionId}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   state(r.data,'cleared');
  }),
  customerLiveLocation:(s:Session,id:number)=>bounded(async signal=>{
   if(!storeId(id))throw new ServiceError(400);
   const r=await api.GET('/delivery-locations/{id}',{signal,headers:headers(s),params:{path:{id}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const d=r.data;
   if(!record(d)||typeof d.latitude!=='number'||!Number.isFinite(d.latitude)||Math.abs(d.latitude)>90||
     typeof d.longitude!=='number'||!Number.isFinite(d.longitude)||Math.abs(d.longitude)>180||
     typeof d.updatedAt!=='string'||!Number.isFinite(Date.parse(d.updatedAt)))throw new ServiceError(503);
   return d;
  })
 };
}
