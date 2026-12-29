import type {ClientContext} from '../../client-context';
import type {Session} from '../identity/contracts';
import {ServiceError} from '../../service-error';
import {record,storeId} from '../../validation/primitives';

export type InquiryNotificationItem={
 id:number;storeId:number;inquiryId:number;sentAt:string;read:boolean;
};
export type InquiryNotificationHistory={items:InquiryNotificationItem[];more:boolean};

export function inquiryNotificationOperations({api,writeHeaders,bounded}:ClientContext){
 return {
  inquiryNotifications:(session:Session,store?:number,before?:number)=>bounded(async(signal):Promise<InquiryNotificationHistory>=>{
   if((store!==undefined&&!storeId(store))||(before!==undefined&&!storeId(before)))throw new ServiceError(400);
   const query={...(store===undefined?{}:{storeId:store}),...(before===undefined?{}:{before})};
   const r=await api.GET('/inquiry-notifications',{signal,headers:writeHeaders(session),params:{query}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const data:unknown=r.data;
   if(!record(data)||Object.keys(data).length!==2||!Array.isArray(data.items)||data.items.length>20||
    typeof data.more!=='boolean'||(data.more&&data.items.length!==20))throw new ServiceError(503);
   const items=data.items.map((value:unknown):InquiryNotificationItem=>{
    if(!record(value)||Object.keys(value).length!==5||!storeId(value.id)||!storeId(value.storeId)||
     !storeId(value.inquiryId)||(store!==undefined&&value.storeId!==store)||typeof value.sentAt!=='string'||
     !Number.isFinite(Date.parse(value.sentAt))||typeof value.read!=='boolean')throw new ServiceError(503);
    return {id:value.id,storeId:value.storeId,inquiryId:value.inquiryId,sentAt:value.sentAt,read:value.read};
   });
   if(items.some((item,index)=>(before!==undefined&&item.id>=before)||
    (index>0&&(items[index-1]?.id??0)<=item.id)))throw new ServiceError(503);
   return {items,more:data.more};
  })
 };
}
