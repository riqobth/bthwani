import * as SecureStore from 'expo-secure-store';
import {Platform} from 'react-native';
import {isNonNilUuid} from '@bthwani/api-client';

const options={keychainAccessible:SecureStore.WHEN_UNLOCKED_THIS_DEVICE_ONLY};
const web=Platform.OS==='web';
const environment=web?'':Array.from(JSON.stringify([
 process.env.EXPO_PUBLIC_API_URL,process.env.EXPO_PUBLIC_IDENTITY_URL,
]),v=>(v.codePointAt(0)??0).toString(16).padStart(6,'0')).join('');

function prefix(scope:string,person:number) {
 if(!/^[a-f0-9]{64}$/.test(scope)||!Number.isSafeInteger(person)||person<1)
  throw new Error('Unverified service owner');
 return `bthwani.enterprise.v1.${scope}.${person}.${environment}`;
}
type CreateCheckpoint={requestId:string;fingerprint:string};
export type UploadCheckpoint=CreateCheckpoint&{id:number;revision:number;kind:string};
function validCreate(value:unknown):value is CreateCheckpoint {
 if(!value||typeof value!=='object')return false;
 const p=value as Partial<CreateCheckpoint>;
 return typeof p.requestId==='string'&&isNonNilUuid(p.requestId)&&
  typeof p.fingerprint==='string'&&/^[0-9a-f]{64}$/.test(p.fingerprint);
}
function validUpload(value:unknown):value is UploadCheckpoint {
 if(!validCreate(value))return false;
 const p=value as Partial<UploadCheckpoint>;
 return Number.isSafeInteger(p.id)&&Number(p.id)>0&&Number.isSafeInteger(p.revision)&&Number(p.revision)>0&&
  typeof p.kind==='string'&&/^[a-z][a-z0-9_]{1,47}$/.test(p.kind);
}
function readRaw(key:string):string|null {
 if(!web)return SecureStore.getItem(key,options);
 const store=globalThis.localStorage;
 let found:string|null=null;
 for(let i=0;i<store.length;i++){
  const item=store.key(i);
  if(!item?.startsWith(key)||(key.endsWith('upload.')===false&&item.startsWith(`${key}upload.`)))continue;
  if(found!==null)throw new Error('Multiple checkpoints');
  found=store.getItem(item);
 }
 return found;
}
// Checkpoints store only UUIDs, SHA-256 fingerprints and routing metadata.
// Drafts and documents never enter browser storage or the device keychain.
export function readEnterpriseCheckpoint(scope:string,person:number):CreateCheckpoint|undefined {
 const raw=readRaw(prefix(scope,person));
 if(!raw)return undefined;
 const value:unknown=JSON.parse(raw);
 if(!validCreate(value))throw new Error('Invalid checkpoint');
 return {requestId:value.requestId,fingerprint:value.fingerprint};
}
export function saveEnterpriseCheckpoint(scope:string,person:number,value:CreateCheckpoint) {
 if(!validCreate(value))throw new Error('Invalid checkpoint');
 const previous=readEnterpriseCheckpoint(scope,person);
 if(previous&&(previous.requestId!==value.requestId||previous.fingerprint!==value.fingerprint))
  throw new Error('Checkpoint occupied');
 const key=prefix(scope,person),raw=JSON.stringify({requestId:value.requestId,fingerprint:value.fingerprint});
 if(web)globalThis.localStorage.setItem(key+value.requestId,raw);else SecureStore.setItem(key,raw,options);
}
export function clearEnterpriseCheckpoint(scope:string,person:number,id:string) {
 const key=prefix(scope,person);
 if(!isNonNilUuid(id))throw new Error('Invalid checkpoint');
 if(readEnterpriseCheckpoint(scope,person)?.requestId!==id)return;
 if(web)globalThis.localStorage.removeItem(key+id);else SecureStore.setItem(key,'',options);
}
export function readEnterpriseUpload(scope:string,person:number):UploadCheckpoint|undefined {
 const raw=readRaw(`${prefix(scope,person)}upload.`);
 if(!raw)return undefined;
 const value:unknown=JSON.parse(raw);
 if(!validUpload(value))throw new Error('Invalid upload checkpoint');
 return {requestId:value.requestId,fingerprint:value.fingerprint,id:value.id,revision:value.revision,kind:value.kind};
}
export function saveEnterpriseUpload(scope:string,person:number,value:UploadCheckpoint) {
 if(!validUpload(value))throw new Error('Invalid upload checkpoint');
 const previous=readEnterpriseUpload(scope,person);
 if(previous&&(previous.requestId!==value.requestId||previous.fingerprint!==value.fingerprint||
  previous.id!==value.id||previous.revision!==value.revision||previous.kind!==value.kind))
  throw new Error('Upload checkpoint occupied');
 const key=`${prefix(scope,person)}upload.${web?value.requestId:''}`;
 const raw=JSON.stringify({requestId:value.requestId,fingerprint:value.fingerprint,
  id:value.id,revision:value.revision,kind:value.kind});
 if(web)globalThis.localStorage.setItem(key,raw);else SecureStore.setItem(key,raw,options);
}
export function clearEnterpriseUpload(scope:string,person:number,id:string) {
 const key=`${prefix(scope,person)}upload.`;
 if(!isNonNilUuid(id))throw new Error('Invalid checkpoint');
 if(readEnterpriseUpload(scope,person)?.requestId!==id)return;
 if(web)globalThis.localStorage.removeItem(key+id);else SecureStore.setItem(key,'',options);
}
