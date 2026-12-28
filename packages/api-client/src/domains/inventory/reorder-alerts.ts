import type {ClientContext} from '../../client-context';
import {ServiceError} from '../../service-error';
import type {components} from '../../generated/api.generated';
import {isNonNilUuid,isTimestamp,record,storeId,trimmedText} from '../../validation/primitives';
import type {Session} from '../identity/contracts';

export type ReorderLocation=components['schemas']['ReorderLocation'];
export type ReorderLocations=components['schemas']['ReorderLocations'];
export type ReorderThresholdState=components['schemas']['ReorderThresholdState'];
export type SetReorderThresholdInput=components['schemas']['SetReorderThresholdInput'];
export type ReorderAlert=components['schemas']['ReorderAlert'];
export type ReorderAlertPage=components['schemas']['ReorderAlertPage'];

function revision(value:unknown):value is string{
 return typeof value==='string'&&/^(0|[1-9][0-9]{0,18})$/.test(value)&&BigInt(value)<=9223372036854775807n;
}
function quantity(value:unknown,min=0):value is number{
 return typeof value==='number'&&Number.isInteger(value)&&value>=min&&value<=2147483647;
}
function parseLocation(value:unknown):ReorderLocation{
 if(!record(value)||Array.isArray(value)||Object.keys(value).length!==8||!isNonNilUuid(value.stockId)||
  (value.branchId!==null&&!isNonNilUuid(value.branchId))||typeof value.enabled!=='boolean'||
  !quantity(value.availableQty)||(value.threshold!==null&&!quantity(value.threshold,1))||!revision(value.revision))
  throw new ServiceError(503);
 return {stockId:value.stockId,branchId:value.branchId,name:trimmedText(value.name,120,503),enabled:value.enabled,
  unit:trimmedText(value.unit,40,503),availableQty:value.availableQty,threshold:value.threshold,revision:value.revision};
}
function parseState(value:unknown,store:number,item:number,stock:string):ReorderThresholdState{
 if(!record(value)||Object.keys(value).length!==3||value.storeId!==store||value.itemId!==item)throw new ServiceError(503);
 const location=parseLocation(value.location);
 if(location.stockId!==stock)throw new ServiceError(503);
 return {storeId:store,itemId:item,location};
}
export function parseReorderAlert(value:unknown,store:number):ReorderAlert{
 if(!record(value)||Object.keys(value).length!==12||!storeId(value.id)||!storeId(value.itemId)||value.storeId!==store||
  !isNonNilUuid(value.stockId)||typeof value.read!=='boolean'||typeof value.measured!=='boolean'||
  !quantity(value.availableQty)||!quantity(value.threshold,1)||value.availableQty>=value.threshold||!isTimestamp(value.triggeredAt))
  throw new ServiceError(503);
 return {id:value.id,storeId:store,itemId:value.itemId,stockId:value.stockId,title:trimmedText(value.title,120,503),
  locationName:trimmedText(value.locationName,120,503),unit:trimmedText(value.unit,40,503),
  availableQty:value.availableQty,threshold:value.threshold,triggeredAt:value.triggeredAt,read:value.read,measured:value.measured};
}
function ids(store:number,item?:number,stock?:string){
 if(!storeId(store)||(item!==undefined&&!storeId(item))||(stock!==undefined&&!isNonNilUuid(stock)))throw new ServiceError(400);
}
export function reorderInventoryOperations({api,headers,writeHeaders,bounded}:ClientContext){
 return {
  reorderLocations:(s:Session,store:number,item:number,after?:string)=>bounded(async signal=>{
   ids(store,item,after);
   const r=await api.GET('/stores/{id}/items/{itemId}/reorder-locations',{signal,cache:'no-store',headers:headers(s),
    params:{path:{id:store,itemId:item},query:{after}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const v:unknown=r.data;
   if(!record(v)||Object.keys(v).length!==5||v.storeId!==store||v.itemId!==item||!Array.isArray(v.branches)||
    v.branches.length>50||(v.next!==null&&!isNonNilUuid(v.next)))throw new ServiceError(503);
   const central=parseLocation(v.central),branches=v.branches.map(parseLocation);
   if(central.branchId!==null||!central.enabled||branches.some((b,i)=>b.branchId===null||
    b.stockId<=(i?branches[i-1]?.stockId??'':after??'')||b.stockId===central.stockId)||
    (v.next!==null&&(branches.length!==50||v.next!==branches.at(-1)?.stockId)))throw new ServiceError(503);
   return {storeId:store,itemId:item,central,branches,next:v.next} as ReorderLocations;
  }),
  reorderThreshold:(s:Session,store:number,item:number,stock:string)=>bounded(async signal=>{
   ids(store,item,stock);
   const r=await api.GET('/stores/{id}/items/{itemId}/stocks/{stockId}/reorder-threshold',{signal,cache:'no-store',
    headers:headers(s),params:{path:{id:store,itemId:item,stockId:stock}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return parseState(r.data,store,item,stock);
  }),
  setReorderThreshold:(s:Session,store:number,item:number,stock:string,input:SetReorderThresholdInput)=>bounded(async signal=>{
   ids(store,item,stock);
   if(!revision(input.revision)||BigInt(input.revision)>=9223372036854775807n||
    (input.threshold!==null&&!quantity(input.threshold,1)))throw new ServiceError(400);
   try{trimmedText(input.unit,40,400)}catch{throw new ServiceError(400)}
   const r=await api.PUT('/stores/{id}/items/{itemId}/stocks/{stockId}/reorder-threshold',{signal,headers:writeHeaders(s),
    params:{path:{id:store,itemId:item,stockId:stock}},body:input});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const result=parseState(r.data,store,item,stock);
   if(result.location.unit!==input.unit||result.location.threshold!==input.threshold)throw new ServiceError(503);
   return result;
  }),
 };
}
export function reorderNotificationOperations({api,headers,writeHeaders,bounded}:ClientContext){
 return {
  reorderNotifications:(s:Session,store:number,before?:number)=>bounded(async signal=>{
   ids(store);if(before!==undefined&&!storeId(before))throw new ServiceError(400);
   const r=await api.GET('/stores/{id}/reorder-alerts',{signal,cache:'no-store',headers:headers(s),
    params:{path:{id:store},query:{before:before?.toString()}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const v:unknown=r.data;
   if(!record(v)||Object.keys(v).length!==2||!Array.isArray(v.items)||v.items.length>50||
    (v.next!==null&&!storeId(v.next)))throw new ServiceError(503);
   const items=v.items.map(a=>parseReorderAlert(a,store));
   if(items.some((a,i)=>a.id>=(i?items[i-1]?.id??0:before??Number.MAX_SAFE_INTEGER+1))||
    (v.next!==null&&(items.length!==50||v.next!==items.at(-1)?.id)))throw new ServiceError(503);
   return {items,next:v.next} as ReorderAlertPage;
  }),
  readReorderNotification:(s:Session,store:number,alert:number)=>bounded(async signal=>{
   ids(store);if(!storeId(alert))throw new ServiceError(400);
   const r=await api.PUT('/stores/{id}/reorder-alerts/{alertId}/read',{signal,headers:writeHeaders(s),
    params:{path:{id:store,alertId:alert}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const result=parseReorderAlert(r.data,store);
   if(result.id!==alert||!result.read)throw new ServiceError(503);
   return result;
  }),
 };
}
