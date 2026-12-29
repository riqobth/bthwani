import {Platform} from 'react-native';
import * as SecureStore from 'expo-secure-store';

export type CodAttempt={requestId:string;netCashMinor:number;currency:string;kind:'collect'|'discrepancy'};
type Attempts=Record<string,CodAttempt>;
const options={keychainAccessible:SecureStore.WHEN_UNLOCKED_THIS_DEVICE_ONLY};
let writes:Promise<unknown>=Promise.resolve();

export function codStorageKey(scope:string|undefined){
 if(!scope||!/^[a-f0-9]{64}$/.test(scope))return undefined;
 const origins=Platform.OS==='web'?window.location.origin:[
  process.env.EXPO_PUBLIC_API_URL,process.env.EXPO_PUBLIC_IDENTITY_URL
 ].map(value=>{try{return new URL(value??'').origin}catch{return ''}}).join('|');
 if(!origins)return undefined;
 const encoded=Array.from(origins,c=>c.charCodeAt(0).toString(16).padStart(4,'0')).join('');
 return 'bthwani.cod.attempts.v1.'+encoded+'.'+scope;
}
function valid(a:CodAttempt){
 return !!a&&Object.keys(a).length===4&&typeof a.currency==='string'&&/^[A-Z]{3}$/.test(a.currency)&&typeof a.requestId==='string'&&
  /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/.test(a.requestId)&&
  Number.isSafeInteger(a.netCashMinor)&&a.netCashMinor>=0&&
  (a.kind==='collect'||a.kind==='discrepancy')&&(a.kind!=='collect'||a.netCashMinor>0);
}
export async function readCodAttempts(key:string):Promise<Attempts>{
 const raw=Platform.OS==='web'?localStorage.getItem(key):await SecureStore.getItemAsync(key,options);
 if(raw===null)return {};
 const a=JSON.parse(raw) as Attempts;
 if(!a||typeof a!=='object'||Array.isArray(a)||Object.entries(a).some(([id,v])=>!/^[1-9][0-9]*$/.test(id)||!Number.isSafeInteger(Number(id))||!valid(v)))throw new Error('Invalid saved attempts');
 return a;
}
function update(key:string,change:(a:Attempts)=>void){
 const work=writes.then(async()=>{
  const a=await readCodAttempts(key);change(a);
  const raw=JSON.stringify(a);
  if(Platform.OS==='web')localStorage.setItem(key,raw);
  else await SecureStore.setItemAsync(key,raw,options);
  const verified=await readCodAttempts(key);
  if(JSON.stringify(verified)!==raw)throw new Error('Storage unavailable');
 });
 writes=work.catch(()=>undefined);
 return work;
}
export function saveCodAttempt(key:string,id:number,attempt:CodAttempt){
 return update(key,a=>{if(a[id])throw new Error('Pending attempt');a[id]=attempt});
}
export function removeCodAttempt(key:string,id:number,attempt:CodAttempt){
 return update(key,a=>{
  const saved=a[id];
  if(saved?.requestId===attempt.requestId&&saved.netCashMinor===attempt.netCashMinor&&saved.currency===attempt.currency&&saved.kind===attempt.kind)delete a[id];
 });
}
