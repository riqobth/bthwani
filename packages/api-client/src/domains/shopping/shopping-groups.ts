import type {ClientContext} from '../../client-context';
import type {Session} from '../identity/contracts';
import type {components} from '../../generated/api.generated.ts';
import {ServiceError} from '../../service-error';
import {isNonNilUuid,record,storeId} from '../../validation/primitives';

type S=components['schemas'];
export type ShoppingGroupHubItem=S['ShoppingGroupHubItem'];
export type ShoppingGroupReadyRequest=S['ShoppingGroupReadyRequest'];
export type ShoppingGroupCandidate=S['ShoppingGroupCandidate'];
export type ShoppingGroup=S['ShoppingGroup'];
export type ShoppingGroupItem=S['ShoppingGroupItem'];
export type ShoppingGroupDelivery=S['ShoppingGroupDelivery'];
export type ShoppingGroupDeliveryDetails=S['ShoppingGroupDeliveryDetails'];
export type ShoppingLegacyGroup=S['ShoppingLegacyGroup'];
export type CreateShoppingGroupInput=S['CreateShoppingGroupInput'];
export type ShoppingGroupActionInput=S['ShoppingGroupActionInput'];
export type ShoppingGroupItemActionInput=S['ShoppingGroupItemActionInput'];
export type ShoppingGroupCustodyInput=S['ShoppingGroupCustodyInput'];
export type ShoppingGroupConfirmInput=S['ShoppingGroupConfirmInput'];
export type ShoppingLegacyResolveInput=S['ShoppingLegacyResolveInput'];
export type ShoppingGroupMutation=S['ShoppingGroupMutation'];
export type ShoppingGroupConfirmation=S['ShoppingGroupConfirmation'];

const invalid=():never=>{throw new ServiceError(400)};
const unavailable=():never=>{throw new ServiceError(503)};
const keys=(v:Record<string,unknown>,names:string[])=>Object.keys(v).length===names.length&&names.every(k=>k in v);
const states=['offered','accepted','closed','cancelled','declined'];
const itemStates=['offered','at_hub','release_pending','in_transit','return_pending','delivered','returned','cancelled'];
const positive=(...ids:unknown[])=>{if(!ids.every(storeId))invalid()};
const command=(v:unknown)=>{if(!isNonNilUuid(v))invalid()};
const note=(v:unknown)=>typeof v==='string'&&v.trim()===v&&v.length>0&&Array.from(v).length<=500&&
 Array.from(v,c=>c.codePointAt(0)??0).every(n=>n>=32&&(n<127||n>159));
const result=(r:{response:Response;data?:unknown}):unknown=>{
 if(!r.response.ok)throw new ServiceError(r.response.status);return r.data;
};
function candidate(v:unknown):ShoppingGroupCandidate {
 if(!record(v)||!keys(v,['captainPersonId','vehicleId','vehicleType','selectionRevision','identityRevision','completedStoreMissions'])||
 !storeId(v.captainPersonId)||!storeId(v.vehicleId)||typeof v.vehicleType!=='string'||!v.vehicleType||
 !storeId(v.selectionRevision)||!storeId(v.identityRevision)||!storeId(v.completedStoreMissions))return unavailable();
 return v as ShoppingGroupCandidate;
}
function group(v:unknown):ShoppingGroup {
 if(!record(v)||!keys(v,['id','captainPersonId','vehicleId','selectionRevision','identityRevision','state','revision','items'])||
 !storeId(v.id)||!storeId(v.captainPersonId)||!storeId(v.vehicleId)||!storeId(v.selectionRevision)||
 !storeId(v.identityRevision)||!storeId(v.revision)||typeof v.state!=='string'||!states.includes(v.state)||
 !Array.isArray(v.items)||v.items.length<1||v.items.length>20)return unavailable();
 let previous=0;
 for(const i of v.items){
  if(!record(i)||!keys(i,['requestId','revision','requestRevision','state'])||!storeId(i.requestId)||
   i.requestId<=previous||!storeId(i.revision)||!storeId(i.requestRevision)||typeof i.state!=='string'||!itemStates.includes(i.state))return unavailable();
  previous=i.requestId;
 }
 return v as ShoppingGroup;
}
function page<T>(v:unknown,parse:(x:unknown)=>T):{items:T[];next:number|null}{
 if(!record(v)||!keys(v,['items','next'])||!Array.isArray(v.items)||v.items.length>50||
 (v.next!==null&&!storeId(v.next)))return unavailable();
 return {items:v.items.map(parse),next:v.next as number|null};
}
function mutation(v:unknown,id?:number):ShoppingGroupMutation {
 if(!record(v)||!keys(v,['id','revision'])||!storeId(v.id)||!storeId(v.revision)||(id!==undefined&&id!==v.id))return unavailable();
 return v as ShoppingGroupMutation;
}
function action(b:ShoppingGroupActionInput){if(!record(b))invalid();command(b.commandId);positive(b.revision)}
function itemAction(b:ShoppingGroupItemActionInput){if(!record(b))invalid();command(b.commandId);positive(b.groupRevision,b.itemRevision)}
function custody(b:ShoppingGroupCustodyInput){itemAction(b);if(!note(b.conditionNote))invalid()}
function cursor(before?:number){if(before!==undefined)positive(before);return before===undefined?{}:{before}}
export function shoppingGroupOperations({api,headers,writeHeaders,bounded}:ClientContext){
 return {
  operatorShoppingGroupHubItems:(s:Session,before?:number)=>bounded(async signal=>
   page(result(await api.GET('/operator/shopping/group-hub-items',{signal,headers:headers(s),params:{query:cursor(before)}})),v=>{
    if(!record(v)||!keys(v,['groupId','groupRevision','requestId','itemRevision','state','captainPersonId','productUrl','quantity','purchaseRef'])||
     !storeId(v.groupId)||!storeId(v.groupRevision)||!storeId(v.requestId)||!storeId(v.itemRevision)||!storeId(v.captainPersonId)||
     !storeId(v.quantity)||typeof v.productUrl!=='string'||!/^https?:\/\//.test(v.productUrl)||
     typeof v.purchaseRef!=='string'||!v.purchaseRef||typeof v.state!=='string'||
     !['at_hub','release_pending','in_transit','return_pending'].includes(v.state))return unavailable();
    return v as ShoppingGroupHubItem;
   })),
  operatorShoppingGroupReadyRequests:(s:Session,before?:number)=>bounded(async signal=>
   page(result(await api.GET('/operator/shopping/group-ready-requests',{signal,headers:headers(s),params:{query:cursor(before)}})),v=>{
    if(!record(v)||!keys(v,['id','revision','productUrl','optionsText','quantity','serviceArea'])||!storeId(v.id)||
     !storeId(v.revision)||typeof v.productUrl!=='string'||!/^https?:\/\//.test(v.productUrl)||
     typeof v.optionsText!=='string'||!storeId(v.quantity)||typeof v.serviceArea!=='string')return unavailable();
    return v as ShoppingGroupReadyRequest;
   })),
  operatorShoppingGroupCandidates:(s:Session,before?:number)=>bounded(async signal=>
   page(result(await api.GET('/operator/shopping/group-candidates',{signal,headers:headers(s),params:{query:cursor(before)}})),candidate)),
  operatorShoppingGroups:(s:Session,before?:number)=>bounded(async signal=>
   page(result(await api.GET('/operator/shopping/groups',{signal,headers:headers(s),params:{query:cursor(before)}})),group)),
  captainShoppingGroups:(s:Session,before?:number)=>bounded(async signal=>
   page(result(await api.GET('/captain/shopping/groups',{signal,headers:headers(s),params:{query:cursor(before)}})),group)),
  createShoppingGroup:(s:Session,b:CreateShoppingGroupInput)=>bounded(async signal=>{
   if(!record(b))invalid();command(b.commandId);positive(b.captainPersonId,b.vehicleId,b.selectionRevision,b.identityRevision);
   if(!Array.isArray(b.requests)||b.requests.length<1||b.requests.length>20)invalid();
   let prev=0;for(const r of b.requests){if(!record(r))invalid();positive(r.id,r.revision);if(r.id<=prev)invalid();prev=r.id}
   return mutation(result(await api.POST('/operator/shopping/groups',{signal,headers:writeHeaders(s),body:b})));
  }),
  cancelShoppingGroup:(s:Session,id:number,b:ShoppingGroupActionInput)=>bounded(async signal=>{
   positive(id);action(b);return mutation(result(await api.POST('/operator/shopping/groups/{id}/cancel',{signal,headers:writeHeaders(s),params:{path:{id}},body:b})),id);
  }),
  respondShoppingGroup:(s:Session,id:number,b:ShoppingGroupActionInput,decision:'accept'|'decline')=>bounded(async signal=>{
   positive(id);action(b);
   const params={path:{id}};
   const response=decision==='accept'
    ?await api.POST('/captain/shopping/groups/{id}/accept',{signal,headers:writeHeaders(s),params,body:b})
    :await api.POST('/captain/shopping/groups/{id}/decline',{signal,headers:writeHeaders(s),params,body:b});
   return mutation(result(response),id);
  }),
  cancelShoppingGroupItem:(s:Session,id:number,requestId:number,b:ShoppingGroupItemActionInput)=>bounded(async signal=>{
   positive(id,requestId);itemAction(b);
   return mutation(result(await api.POST('/operator/shopping/groups/{id}/items/{requestId}/cancel',{signal,headers:writeHeaders(s),params:{path:{id,requestId}},body:b})),id);
  }),
  shoppingGroupCustody:(s:Session,id:number,requestId:number,b:ShoppingGroupCustodyInput,decision:'release'|'receive_return')=>bounded(async signal=>{
   positive(id,requestId);custody(b);const params={path:{id,requestId}};
   const response=decision==='release'
    ?await api.POST('/operator/shopping/groups/{id}/items/{requestId}/release',{signal,headers:writeHeaders(s),params,body:b})
    :await api.POST('/operator/shopping/groups/{id}/items/{requestId}/receive-return',{signal,headers:writeHeaders(s),params,body:b});
   return mutation(result(response),id);
  }),
  captainShoppingGroupItemAction:(s:Session,id:number,requestId:number,b:ShoppingGroupItemActionInput,decision:'acknowledge'|'return')=>bounded(async signal=>{
   positive(id,requestId);itemAction(b);const params={path:{id,requestId}};
   const response=decision==='acknowledge'
    ?await api.POST('/captain/shopping/groups/{id}/items/{requestId}/acknowledge',{signal,headers:writeHeaders(s),params,body:b})
    :await api.POST('/captain/shopping/groups/{id}/items/{requestId}/return',{signal,headers:writeHeaders(s),params,body:b});
   return mutation(result(response),id);
  }),
  captainShoppingGroupItem:(s:Session,id:number,requestId:number)=>bounded(async signal=>{
   positive(id,requestId);
   const v=result(await api.GET('/captain/shopping/groups/{id}/items/{requestId}',{signal,headers:headers(s),params:{path:{id,requestId}}}));
   if(!record(v)||!keys(v,['requestId','recipientName','address','serviceArea','city','latitude','longitude','proof'])||
    v.requestId!==requestId||typeof v.recipientName!=='string'||!v.recipientName||typeof v.address!=='string'||!v.address||
    typeof v.serviceArea!=='string'||typeof v.city!=='string'||typeof v.proof!=='string'||!/^[0-9A-F]{8}$/.test(v.proof)||
    !((v.latitude===null&&v.longitude===null)||(typeof v.latitude==='number'&&Math.abs(v.latitude)<=90&&typeof v.longitude==='number'&&Math.abs(v.longitude)<=180)))return unavailable();
   return v as ShoppingGroupDeliveryDetails;
  }),
  customerShoppingDeliveryItems:(s:Session,before?:number)=>bounded(async signal=>
   page(result(await api.GET('/shopping/delivery-items',{signal,headers:headers(s),params:{query:cursor(before)}})),v=>{
    if(!record(v)||!keys(v,['groupId','requestId','revision','state'])||!storeId(v.groupId)||!storeId(v.requestId)||
     !storeId(v.revision)||(v.state!=='in_transit'&&v.state!=='return_pending'))return unavailable();
    return v as ShoppingGroupDelivery;
   })),
  confirmShoppingGroupDelivery:(s:Session,id:number,requestId:number,b:ShoppingGroupConfirmInput)=>bounded(async signal=>{
   positive(id,requestId);if(!record(b))invalid();command(b.commandId);positive(b.itemRevision);
   if(typeof b.proof!=='string'||!/^[0-9A-F]{8}$/.test(b.proof))invalid();
   const v=result(await api.POST('/shopping/groups/{id}/items/{requestId}/confirm',{signal,headers:writeHeaders(s),params:{path:{id,requestId}},body:b}));
   if(record(v)&&keys(v,['proofRejected','retryAfterSeconds'])&&v.proofRejected===true&&storeId(v.retryAfterSeconds))
    return v as ShoppingGroupConfirmation;
   return mutation(v,id);
  }),
  operatorShoppingLegacyGroups:(s:Session)=>bounded(async signal=>{
   const v=result(await api.GET('/operator/shopping/legacy-groups',{signal,headers:headers(s)}));
   if(!Array.isArray(v)||v.length>50)return unavailable();
   for(const i of v)if(!record(i)||!keys(i,['requestId','oldGroup','personId','revision','oldState'])||!storeId(i.requestId)||!storeId(i.revision)||
    (i.oldGroup!==null&&typeof i.oldGroup!=='string')||(i.personId!==null&&!storeId(i.personId))||
    (i.oldState!=='grouped_assigned'&&i.oldState!=='delivered'))return unavailable();
   return v as ShoppingLegacyGroup[];
  }),
  confirmLegacyShoppingDelivery:(s:Session,id:number,b:ShoppingGroupActionInput)=>bounded(async signal=>{
   positive(id);action(b);
   return mutation(result(await api.POST('/shopping/requests/{id}/confirm-legacy-delivery',{signal,headers:writeHeaders(s),params:{path:{id}},body:b})),id);
  }),
  resolveShoppingLegacyGroup:(s:Session,id:number,b:ShoppingLegacyResolveInput)=>bounded(async signal=>{
   positive(id);action(b);if(!note(b.conditionNote))invalid();
   return mutation(result(await api.POST('/operator/shopping/legacy-groups/{id}/resolve',{signal,headers:writeHeaders(s),params:{path:{id}},body:b})),id);
  }),
 };
}
