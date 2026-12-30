import * as SecureStore from 'expo-secure-store';
import {Platform} from 'react-native';
import {isNonNilUuid} from '@bthwani/api-client';

const web=Platform.OS==='web';
const options={keychainAccessible:SecureStore.WHEN_UNLOCKED_THIS_DEVICE_ONLY};
const environment=web?'':Array.from(JSON.stringify([
 process.env.EXPO_PUBLIC_API_URL,process.env.EXPO_PUBLIC_IDENTITY_URL,
]),v=>(v.codePointAt(0)??0).toString(16).padStart(6,'0')).join('');

type Kind='product-report'|'ride-case'|'ride-safety'|'captain-safety'|'captain-reply';
function checkpointKey(kind:Kind,scope:string,person:number,target:number){
 if(!/^[a-f0-9]{64}$/.test(scope)||!Number.isSafeInteger(person)||person<1||!Number.isSafeInteger(target)||target<1)
  throw new Error('Invalid support scope');
 return `bthwani.${kind}.v1.${scope}.${person}.${environment}.${target}`;
}
export function readSupportCheckpoint(kind:Kind,scope:string,person:number,target:number):string|undefined {
 const key=checkpointKey(kind,scope,person,target);
 const id=web?globalThis.localStorage.getItem(key):SecureStore.getItem(key,options);
 if(id===null||id==='')return undefined;
 if(!isNonNilUuid(id)||id!==id.toLowerCase())throw new Error('Invalid support checkpoint');
 return id;
}
export function saveSupportCheckpoint(kind:Kind,scope:string,person:number,target:number,id:string){
 if(!isNonNilUuid(id)||id!==id.toLowerCase())throw new Error('Invalid support checkpoint');
 const previous=readSupportCheckpoint(kind,scope,person,target);
 if(previous&&previous!==id)throw new Error('Support checkpoint occupied');
 const key=checkpointKey(kind,scope,person,target);
 if(web)globalThis.localStorage.setItem(key,id);else SecureStore.setItem(key,id,options);
}
export function clearSupportCheckpoint(kind:Kind,scope:string,person:number,target:number,id:string){
 if(readSupportCheckpoint(kind,scope,person,target)!==id)return;
 const key=checkpointKey(kind,scope,person,target);
 if(web)globalThis.localStorage.removeItem(key);else SecureStore.setItem(key,'',options);
}
