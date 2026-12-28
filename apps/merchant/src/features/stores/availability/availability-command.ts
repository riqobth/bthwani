import { validStoreAvailabilityInput, type SetStoreAvailabilityInput, type StoreAvailability } from '@bthwani/api-client';
import { Platform } from 'react-native';
import { createCommandSlot, nativeCommandEnvironment } from '../../../commands/command-slot';

import { nativeCommandStorage, webCommandStorage } from '../../../commands/command-storage';

// The Store's revision is the command fence. Replaying the same revision can
// commit at most once, even if an earlier response was lost.
export function availabilityCommandSlot(scope:string|undefined,storeId:number|undefined){
 if(!scope||!/^[a-f0-9]{64}$/.test(scope)||!storeId||storeId<1||!Number.isSafeInteger(storeId))return null;
 try{
  const environment=Platform.OS==='web'?undefined:nativeCommandEnvironment(
   process.env.EXPO_PUBLIC_API_URL??'',process.env.EXPO_PUBLIC_IDENTITY_URL??'');
  return createCommandSlot<SetStoreAvailabilityInput>({
   prefix:'bthwani.merchant.store-availability.v1.',scope,entityKey:storeId,
   storage:Platform.OS==='web'?webCommandStorage:nativeCommandStorage,
   environment,validate:validStoreAvailabilityInput,requestId:value=>value.revision,
  });
 }catch{return null}
}

export function retainCurrentAvailability(current:StoreAvailability):SetStoreAvailabilityInput{
 return {acceptingOrders:current.acceptingOrders,pauseReason:current.pauseReason,
  pickupEnabled:current.pickupEnabled,deliveryEnabled:current.deliveryEnabled,revision:current.revision};
}
