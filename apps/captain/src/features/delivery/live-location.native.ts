import {useSyncExternalStore} from 'react';
import {Platform} from 'react-native';
import {uuid} from 'expo';
import * as Location from 'expo-location';
import * as TaskManager from 'expo-task-manager';
import * as SecureStore from 'expo-secure-store';
import {nativeSessionFromToken,productClient,ServiceError} from '@bthwani/api-client';
import {canContinueLocation,canRecoverLocation,startLocationCollection,stopLocationCollection} from './stop-location';
import {localSimulation,syntheticLocation} from '@bthwani/ui-expo/local-simulation';

const task='bthwani-captain-live-location';
const key='bthwani.captain.live-location.v1';
type Saved={orderId:number;sessionId:string;token?:string;personId?:number;api:string;identity:string;phase:'starting'|'active'|'stopping'};
export const trackingAvailable=Platform.OS==='android'||Platform.OS==='ios';
const listeners=new Set<()=>void>();
let current:number|null=null;
let simulatedSession:string|null=null;
let simulatedTimer:ReturnType<typeof setInterval>|undefined;
let queue:Promise<unknown>=Promise.resolve();
function serial<T>(work:()=>Promise<T>):Promise<T>{
 const next=queue.catch(()=>{}).then(work);queue=next;return next;
}
function update(id:number|null){current=id;for(const fn of listeners)fn();}
const subscribe=(fn:()=>void)=>{listeners.add(fn);return ()=>{listeners.delete(fn)}};
export function useTracking(){return useSyncExternalStore(subscribe,()=>current,()=>null);}
const options={keychainAccessible:SecureStore.AFTER_FIRST_UNLOCK_THIS_DEVICE_ONLY};
function origins(){return {api:process.env.EXPO_PUBLIC_API_URL,identity:process.env.EXPO_PUBLIC_IDENTITY_URL};}
async function read():Promise<Saved|null>{
 const raw=await SecureStore.getItemAsync(key,options);
 if(!raw)return null;
 if(raw.length>6000)throw new Error('location-storage');
 const v=JSON.parse(raw) as Saved;const {api,identity}=origins();
 if(!api||!identity||v.api!==api||v.identity!==identity||!Number.isSafeInteger(v.orderId)||v.orderId<1||
   (!nativeSessionFromToken(v.token)&&!(v.phase==='stopping'&&!v.token))||typeof v.sessionId!=='string'||
   !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(v.sessionId)||
   (v.personId!==undefined&&(!Number.isSafeInteger(v.personId)||v.personId<1))||
   (v.phase!==undefined&&!['starting','active','stopping'].includes(v.phase)))throw new Error('location-storage');
 // Records written by older clients represent an active session.
 return {...v,phase:v.phase??'active'};
}
async function persist(saved:Saved){await SecureStore.setItemAsync(key,JSON.stringify(saved),options);}
const quarantineKey=key+'.pending';
async function pending():Promise<Saved[]>{
 const raw=await SecureStore.getItemAsync(quarantineKey,options);
 if(!raw)return [];
 const list:unknown=JSON.parse(raw);
 if(!Array.isArray(list)||list.length>16)throw new Error('location-storage');
 return list as Saved[];
}
async function savePending(list:Saved[]){
 if(list.length)await SecureStore.setItemAsync(quarantineKey,JSON.stringify(list),options);
 else await SecureStore.deleteItemAsync(quarantineKey,options);
}
// Stop collection before moving an unreadable or differently configured
// record aside. Never send its credential to another origin.
async function quarantineSession(){
 await stopNative();update(null);
 const raw=await SecureStore.getItemAsync(key,options);
 if(!raw)return;
 let v:Partial<Saved>={};
 try{v=JSON.parse(raw) as Partial<Saved>;}catch{}
 if(v&&Number.isSafeInteger(v.orderId)&&Number(v.orderId)>0&&typeof v.sessionId==='string'&&
    /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(v.sessionId)&&
    typeof v.api==='string'&&typeof v.identity==='string'){
  const list=await pending();
  if(!list.some(item=>item.sessionId===v.sessionId&&item.api===v.api&&item.identity===v.identity)){
   if(list.length>=16)throw new Error('location-storage');
   list.push({orderId:Number(v.orderId),sessionId:v.sessionId,api:v.api,identity:v.identity,
    personId:Number.isSafeInteger(v.personId)?v.personId:undefined,phase:'stopping'});
   await savePending(list);
  }
 }
 await SecureStore.deleteItemAsync(key,options);
}
async function recoverPending(ids:number[],token?:string){
 if(!token)return;
 const session=nativeSessionFromToken(token);if(!session)return;
 const list=await pending();if(!list.length)return;
 const {api,identity}=origins();if(!api||!identity)return;
 const candidates=list.filter(v=>v.api===api&&v.identity===identity&&
  (v.personId!==undefined||ids.includes(v.orderId)));
 if(!candidates.length)return;
 const client=productClient(api,identity,'native');
 const profile=await client.me(session);
 for(const item of candidates){
  if(!canRecoverLocation(item.personId,profile.personId,item.orderId,ids))continue;
  try{
   await client.clearLiveLocation(session,item.orderId,item.sessionId);
   await savePending(list.filter(v=>v!==item));
   list.splice(list.indexOf(item),1);
  }catch{}
 }
}

async function stopNative(){
 if(simulatedTimer){clearInterval(simulatedTimer);simulatedTimer=undefined;}
 simulatedSession=null;
 if(await Location.hasStartedLocationUpdatesAsync(task))await Location.stopLocationUpdatesAsync(task);
}
function connection(v:Saved,token=v.token){
 const session=nativeSessionFromToken(token);
 if(!session)throw new Error('session');
 return {client:productClient(v.api,v.identity,'native'),session};
}
async function stopInternal(expectedSession?:string,recoveryToken?:string):Promise<boolean>{
 let saved:Saved|null;
 try{saved=await read();}catch{
  await quarantineSession();return true;
 }
 if(expectedSession&&saved?.sessionId!==expectedSession)return false;
 if(!saved){await stopNative();update(null);return true;}
 const intent=saved;
 return stopLocationCollection({
  markStopping:()=>persist({...intent,phase:'stopping'}),
  stopNative,
  nativeStopped:()=>update(null),
  clearStorage:()=>SecureStore.deleteItemAsync(key,options),
  clearRemote:async()=>{const {client,session}=connection(intent,recoveryToken??intent.token);await client.clearLiveLocation(session,intent.orderId,intent.sessionId)}
 });
}
export function stopTracking(){return serial(async()=>{
 if(!await stopInternal())throw new Error('location-remote-pending');
});}
export function stopTrackingForLogout(){return serial(async()=>{
 const cleared=await stopInternal();
 if(!cleared){
  const saved=await read();
  if(saved)await persist({...saved,token:undefined,phase:'stopping'});
 }
});}
export function reconcileTracking(ids:number[],token?:string){return serial(async()=>{
 let saved:Saved|null;
 try{saved=await read();}catch{await quarantineSession();saved=null;}
 // Stop the device before any network recovery, even if authentication expired.
 if(saved&&saved.phase!=='active'){await stopNative();update(null);}
 // A task ID can appear on another account's board after reassignment.
 // Never keep collecting with the previous account's credential.
 if(saved?.phase==='active'&&!canContinueLocation(saved.token,token,saved.orderId,ids)){
  await stopInternal(saved.sessionId);
  return;
 }
 try{await recoverPending(ids,token);}catch{}
 if(!saved){await stopNative();update(null);return;}
 if(saved.phase==='stopping'&&token&&(saved.personId!==undefined||ids.includes(saved.orderId))){
  const session=nativeSessionFromToken(token);
  if(session){
   const client=productClient(saved.api,saved.identity,'native');
   const profile=await client.me(session);
   if(canRecoverLocation(saved.personId,profile.personId,saved.orderId,ids)){
    await stopInternal(saved.sessionId,token);return;
   }
   await stopNative();update(null);
   await persist({...saved,token:undefined,phase:'stopping'});
   return;
  }
 }
 if(saved.phase!=='active'||!ids.includes(saved.orderId)||
    !(localSimulation?simulatedSession===saved.sessionId:await Location.hasStartedLocationUpdatesAsync(task))){await stopInternal();return;}
 update(saved.orderId);
});}
export function startTracking(id:number,token:string,destination?:{latitude:number;longitude:number}){return serial(async()=>{
 const {api,identity}=origins();if(!api||!identity||!nativeSessionFromToken(token))throw new Error('configuration');
 if(!localSimulation){
  const foreground=await Location.requestForegroundPermissionsAsync();
  if(foreground.status!=='granted')throw new Error('permission');
  const background=await Location.requestBackgroundPermissionsAsync();
  if(background.status!=='granted')throw new Error('permission');
 }
 // Keep an unresolved scoped stop without blocking a different session.
 if(!await stopInternal())await quarantineSession();
 const sessionForProfile=nativeSessionFromToken(token);
 if(!sessionForProfile)throw new Error('session');
 const profile=await productClient(api,identity,'native').me(sessionForProfile);
 const saved:Saved={orderId:id,sessionId:uuid.v4(),token,personId:profile.personId,api,identity,phase:'starting'};
 const {client,session}=connection(saved);
 const point=destination&&Number.isFinite(destination.latitude)&&Number.isFinite(destination.longitude)&&
  Math.abs(destination.latitude)<=90&&Math.abs(destination.longitude)<=180?destination:syntheticLocation;
 // Persist the key before the request, including when its response is lost.
 await startLocationCollection({
  persistStarting:()=>persist(saved),
  startRemote:()=>client.startLiveLocation(session,id,saved.sessionId).then(()=>{}),
  startNative:()=>localSimulation?client.writeLiveLocation(session,id,saved.sessionId,point.latitude,point.longitude).then(()=>{}):Location.startLocationUpdatesAsync(task,{
   accuracy:Location.Accuracy.Balanced,timeInterval:15000,distanceInterval:25,
   showsBackgroundLocationIndicator:true,
   foregroundService:{notificationTitle:'بثواني · مهمة التوصيل',notificationBody:'تتم مشاركة موقعك أثناء المهمة'},
  }),
  persistActive:()=>persist({...saved,phase:'active'}),
  recover:()=>stopInternal(saved.sessionId)
 });
 if(localSimulation){
  simulatedSession=saved.sessionId;
  simulatedTimer=setInterval(()=>{void serial(async()=>{
   if(simulatedSession===saved.sessionId)
    await client.writeLiveLocation(session,id,saved.sessionId,point.latitude,point.longitude);
  }).catch(()=>{});},15000);
 }
 update(id);
});}

// Expo must register the task at module scope, including headless launches.
TaskManager.defineTask<{locations:Location.LocationObject[]}>(task,async({data,error})=>{
 if(localSimulation)return;
 if(error||!data?.locations?.length)return;
 let saved:Saved|null;try{saved=await read();}catch{return;}if(!saved||saved.phase!=='active')return;
 const point=data.locations[data.locations.length-1];
 if(!point||Date.now()-point.timestamp>90000)return;
 try{
  const {client,session}=connection(saved);
  await client.writeLiveLocation(session,saved.orderId,saved.sessionId,point.coords.latitude,point.coords.longitude);
 }catch(e){
  if(e instanceof ServiceError&&(e.status===401||e.status===404)){
   await serial(()=>stopInternal(saved.sessionId));
  }
 }
});
