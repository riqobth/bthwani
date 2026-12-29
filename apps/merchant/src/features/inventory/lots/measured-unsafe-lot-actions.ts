import {ServiceError,type UnsafeLotStopInput} from '@bthwani/api-client';
import {CommandStorageError,nativeCommandEnvironment} from '../../../commands/command-slot';
import {nativeCommandStorage,webCommandStorage} from '../../../commands/command-storage';
import {Platform} from 'react-native';
import type {GTINAccess} from '../../catalog/identity/GTINLookup';
import {unsafeLotSlot} from '../commands/stock-command-slots';

export function measuredUnsafeLotActions(access:GTINAccess,onChanged:()=>Promise<void>){
 function slot(root:string){
  const scope=access.client.context(access.session);
  if(!scope||!access.active)return null;
  try{return Platform.OS==='web'?unsafeLotSlot(scope,root,webCommandStorage):
   unsafeLotSlot(scope,root,nativeCommandStorage,nativeCommandEnvironment(
    process.env.EXPO_PUBLIC_API_URL??'',process.env.EXPO_PUBLIC_IDENTITY_URL??''))}
  catch{return null}
 }
 return {
  lotBalances:(item:number,before?:string)=>access.client.stockLotBalances(access.session,access.storeId,item,before),
  unsafeRecovery:(item:number,root:string)=>{
   const current=slot(root);if(!current)return 'unavailable' as const;
   const pending=current.read();
   if(!pending||pending==='unavailable')return pending;
   return pending.storeId===access.storeId&&pending.itemId===item?pending.input:'unavailable' as const;
  },
  stopUnsafe:async(item:number,root:string,input:UnsafeLotStopInput)=>{
   const current=slot(root);if(!current)throw new CommandStorageError();
   const pending=current.read();
   if(pending==='unavailable')throw new CommandStorageError();
   if(pending&&(pending.storeId!==access.storeId||pending.itemId!==item||
    JSON.stringify(pending.input)!==JSON.stringify(input)))throw new ServiceError(403);
   if(!pending&&!current.write({storeId:access.storeId,itemId:item,input}))throw new CommandStorageError();
   try{
    await access.client.stopUnsafeLot(access.session,access.storeId,item,input);
    current.remove(input.requestId);
    await onChanged();
   }catch(error){
    if(error instanceof ServiceError&&[400,409].includes(error.status))current.remove(input.requestId);
    throw error;
   }
  },
 };
}
