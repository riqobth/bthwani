import * as SecureStore from 'expo-secure-store';
import {Platform} from 'react-native';
import {isNonNilUuid} from '@bthwani/api-client';

// Store only command identities. Delivery codes and addresses never enter the checkpoint.
const web=Platform.OS==='web';
const options={keychainAccessible:SecureStore.WHEN_UNLOCKED_THIS_DEVICE_ONLY};
const environment=web?'':Array.from(JSON.stringify([
 process.env.EXPO_PUBLIC_API_URL,process.env.EXPO_PUBLIC_IDENTITY_URL,
]),v=>(v.codePointAt(0)??0).toString(16).padStart(6,'0')).join('');
function storage(scope:string,purpose:string){
 if(!/^[a-f0-9]{64}$/.test(scope)||!/^[a-z0-9.-]{1,100}$/.test(purpose))throw new Error('Invalid command scope');
 return 'bthwani.shopgroup.v1.'+scope+'.'+environment+'.'+purpose;
}
export function shoppingGroupCommand(scope:string,purpose:string,create:()=>string):string {
 const key=storage(scope,purpose);
 const existing=web?globalThis.localStorage.getItem(key):SecureStore.getItem(key,options);
 if(existing){if(!isNonNilUuid(existing))throw new Error('Invalid command');return existing}
 const id=create();if(!isNonNilUuid(id))throw new Error('Invalid command');
 if(web)globalThis.localStorage.setItem(key,id);else SecureStore.setItem(key,id,options);
 return id;
}
export function clearShoppingGroupCommand(scope:string,purpose:string){
 const key=storage(scope,purpose);
 if(web)globalThis.localStorage.removeItem(key);else SecureStore.setItem(key,'',options);
}
