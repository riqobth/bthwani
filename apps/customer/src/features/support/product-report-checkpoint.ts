import * as SecureStore from 'expo-secure-store';
import {Platform} from 'react-native';
import {isNonNilUuid} from '@bthwani/api-client';

const web=Platform.OS==='web';
const options={keychainAccessible:SecureStore.WHEN_UNLOCKED_THIS_DEVICE_ONLY};
const environment=web?'':Array.from(JSON.stringify([
 process.env.EXPO_PUBLIC_API_URL,process.env.EXPO_PUBLIC_IDENTITY_URL,
]),v=>(v.codePointAt(0)??0).toString(16).padStart(6,'0')).join('');

function checkpointKey(scope:string,person:number,offer:number){
 if(!/^[a-f0-9]{64}$/.test(scope)||!Number.isSafeInteger(person)||person<1||!Number.isSafeInteger(offer)||offer<1)
  throw new Error('Invalid report scope');
 return `bthwani.product-report.v1.${scope}.${person}.${environment}.${offer}`;
}
export function readProductReportCheckpoint(scope:string,person:number,offer:number):string|undefined {
 const key=checkpointKey(scope,person,offer);
 const id=web?globalThis.localStorage.getItem(key):SecureStore.getItem(key,options);
 if(id===null||id==='')return undefined;
 if(!isNonNilUuid(id)||id!==id.toLowerCase())throw new Error('Invalid report checkpoint');
 return id;
}
export function saveProductReportCheckpoint(scope:string,person:number,offer:number,id:string){
 if(!isNonNilUuid(id)||id!==id.toLowerCase())throw new Error('Invalid report checkpoint');
 const previous=readProductReportCheckpoint(scope,person,offer);
 if(previous&&previous!==id)throw new Error('Report checkpoint occupied');
 const key=checkpointKey(scope,person,offer);
 if(web)globalThis.localStorage.setItem(key,id);else SecureStore.setItem(key,id,options);
}
export function clearProductReportCheckpoint(scope:string,person:number,offer:number,id:string){
 if(readProductReportCheckpoint(scope,person,offer)!==id)return;
 const key=checkpointKey(scope,person,offer);
 if(web)globalThis.localStorage.removeItem(key);else SecureStore.setItem(key,'',options);
}
