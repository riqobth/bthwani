import * as SecureStore from 'expo-secure-store';
import {Platform} from 'react-native';
import {isNonNilUuid} from '@bthwani/api-client';

const web=Platform.OS==='web';
const options={keychainAccessible:SecureStore.WHEN_UNLOCKED_THIS_DEVICE_ONLY};
const environment=web?'':Array.from(JSON.stringify([
 process.env.EXPO_PUBLIC_API_URL,process.env.EXPO_PUBLIC_IDENTITY_URL,
]),v=>(v.codePointAt(0)??0).toString(16).padStart(6,'0')).join('');
export type ShoppingCheckpoint={requestId:string;fingerprint:string;version?:2|3};
function prefix(scope:string,person:number){
 if(!/^[a-f0-9]{64}$/.test(scope)||!Number.isSafeInteger(person)||person<1)throw new Error('Invalid account scope');
 return `bthwani.shopping.v1.${scope}.${person}.${environment}.`;
}
function parse(raw:string):ShoppingCheckpoint {
 const value=JSON.parse(raw) as Partial<ShoppingCheckpoint>;
 if(!isNonNilUuid(value.requestId)||typeof value.fingerprint!=='string'||!/^[0-9a-f]{64}$/.test(value.fingerprint)||
  (value.version!==undefined&&value.version!==2&&value.version!==3))
  throw new Error('Invalid shopping checkpoint');
 return {requestId:value.requestId,fingerprint:value.fingerprint,...(value.version?{version:value.version}:{})};
}
export function readShoppingCheckpoint(scope:string,person:number):ShoppingCheckpoint|undefined {
 const key=prefix(scope,person);
 if(!web){const raw=SecureStore.getItem(key,options);return raw?parse(raw):undefined}
 const storage=globalThis.localStorage;
 const entries:string[]=[];
 for(let i=0;i<storage.length;i++){const k=storage.key(i);if(k?.startsWith(key))entries.push(k)}
 const first=entries.sort()[0];
 if(!first)return undefined;
 const raw=storage.getItem(first);if(!raw)throw new Error('Invalid shopping checkpoint');
 const checkpoint=parse(raw);
 if(first!==key+checkpoint.requestId)throw new Error('Invalid shopping checkpoint');
 return checkpoint;
}
export function saveShoppingCheckpoint(scope:string,person:number,value:ShoppingCheckpoint){
 const key=prefix(scope,person),raw=JSON.stringify(parse(JSON.stringify(value)));
 if(readShoppingCheckpoint(scope,person))throw new Error('Shopping checkpoint occupied');
 if(web)globalThis.localStorage.setItem(key+value.requestId,raw);
 else SecureStore.setItem(key,raw,options);
}
export function upgradeShoppingCheckpoint(scope:string,person:number,old:ShoppingCheckpoint,value:ShoppingCheckpoint){
 const current=readShoppingCheckpoint(scope,person);
 if(!current||current.requestId!==old.requestId||current.fingerprint!==old.fingerprint||current.version!==old.version||old.version===3||
  value.requestId!==old.requestId||value.version!==3)throw new Error('Shopping checkpoint changed');
 const key=prefix(scope,person),raw=JSON.stringify(parse(JSON.stringify(value)));
 if(web)globalThis.localStorage.setItem(key+value.requestId,raw);
 else SecureStore.setItem(key,raw,options);
}
export function clearShoppingCheckpoint(scope:string,person:number,id:string){
 const key=prefix(scope,person);if(!isNonNilUuid(id))throw new Error('Invalid shopping checkpoint');
 if(web)globalThis.localStorage.removeItem(key+id);
 else if(readShoppingCheckpoint(scope,person)?.requestId===id)SecureStore.setItem(key,'',options);
}
