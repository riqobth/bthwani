import type {ClientContext} from '../../client-context';
import {ServiceError} from '../../service-error';
import {isNonNilUuid,record,storeId,trimmedText} from '../../validation/primitives';
import type {Session} from '../identity/contracts';

export type ShoppingListItem={storeId:number;itemId:number;quantity:number};
export type SavedShoppingList={id:string;name:string;items:ShoppingListItem[]};
export type ShoppingLists={revision:string;lists:SavedShoppingList[]};

export function parseShoppingLists(value:unknown,status=503):ShoppingLists{
 const fail=():never=>{throw new ServiceError(status)};
 if(!record(value)||Array.isArray(value)||Object.keys(value).length!==2||
  typeof value.revision!=='string'||!/^(0|[1-9][0-9]{0,15})$/.test(value.revision)||
  !Number.isSafeInteger(Number(value.revision))||!Array.isArray(value.lists)||value.lists.length>20)return fail();
 const ids=new Set<string>();
 const lists=value.lists.map((list:unknown):SavedShoppingList=>{
  if(!record(list)||Array.isArray(list)||Object.keys(list).length!==3||
   !isNonNilUuid(list.id)||list.id!==list.id.toLowerCase()||ids.has(list.id)||
   !Array.isArray(list.items)||list.items.length<1||list.items.length>50)return fail();
  ids.add(list.id);
  const name=trimmedText(list.name,80,status),keys=new Set<string>(),stores=new Set<number>();
  const items=list.items.map((item:unknown):ShoppingListItem=>{
   if(!record(item)||Array.isArray(item)||Object.keys(item).length!==3||
    !storeId(item.storeId)||!storeId(item.itemId)||!storeId(item.quantity)||item.quantity>10000)return fail();
   const key=`${item.storeId}.${item.itemId}`;
   if(keys.has(key))return fail();
   keys.add(key);stores.add(item.storeId);
   return {storeId:item.storeId,itemId:item.itemId,quantity:item.quantity};
  });
  if(stores.size>10)return fail();
  return {id:list.id,name,items};
 });
 return {revision:value.revision,lists};
}

export function savedShoppingListOperations({api,writeHeaders,bounded}:ClientContext){
 return {
  shoppingLists:(session:Session)=>bounded(async signal=>{
   const result=await api.GET('/me/shopping-lists',{signal,headers:writeHeaders(session)});
   if(!result.response.ok)throw new ServiceError(result.response.status);
   return parseShoppingLists(result.data);
  }),
  saveShoppingLists:(session:Session,input:ShoppingLists)=>bounded(async signal=>{
   const body=parseShoppingLists(input,400);
   const revision=Number(body.revision);
   if(revision>=Number.MAX_SAFE_INTEGER)throw new ServiceError(400);
   const result=await api.PUT('/me/shopping-lists',{signal,headers:writeHeaders(session),body});
   if(!result.response.ok)throw new ServiceError(result.response.status);
   const saved=parseShoppingLists(result.data);
   if(saved.revision!==String(revision+1)||JSON.stringify(saved.lists)!==JSON.stringify(body.lists))
    throw new ServiceError(503);
   return saved;
  }),
 };
}
