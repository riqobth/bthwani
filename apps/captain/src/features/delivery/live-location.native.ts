import {useSyncExternalStore} from 'react';
import {Platform} from 'react-native';
import {uuid} from 'expo';
import * as Location from 'expo-location';
import * as TaskManager from 'expo-task-manager';
import * as SecureStore from 'expo-secure-store';
import {nativeSessionFromToken,productClient,ServiceError} from '@bthwani/api-client';
import {stopLocationCollection} from './stop-location';

const task='bthwani-captain-live-location';
const key='bthwani.captain.live-location.v1';
type Saved={orderId:number;sessionId:string;token:string;api:string;identity:string};
export const trackingAvailable=Platform.OS==='android'||Platform.OS==='ios';
const listeners=new Set<()=>void>();
let current:number|null=null;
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
 try{
  const raw=await SecureStore.getItemAsync(key,options);
  if(!raw||raw.length>6000)return null;
  const v=JSON.parse(raw) as Saved;const {api,identity}=origins();
  if(!api||!identity||v.api!==api||v.identity!==identity||!Number.isSafeInteger(v.orderId)||v.orderId<1||
    !nativeSessionFromToken(v.token)||typeof v.sessionId!=='string')return null;
  return v;
 }catch{return null}
}
function connection(v:Saved){
 const session=nativeSessionFromToken(v.token);
 if(!session)throw new Error('session');
 return {client:productClient(v.api,v.identity,'native'),session};
}
async function stopInternal(expectedSession?:string){
 const saved=await read();
 if(expectedSession&&saved?.sessionId!==expectedSession)return;
 await stopLocationCollection({
  clearStorage:()=>SecureStore.deleteItemAsync(key,options),
  stopNative:async()=>{if(await Location.hasStartedLocationUpdatesAsync(task))await Location.stopLocationUpdatesAsync(task)},
  nativeStopped:()=>update(null),
  clearRemote:async()=>{if(saved){const {client,session}=connection(saved);await client.clearLiveLocation(session,saved.orderId,saved.sessionId)}}
 });
}
export function stopTracking(){return serial(stopInternal);}
export function reconcileTracking(ids:number[]){return serial(async()=>{
 const saved=await read();
 if(!saved){if(await Location.hasStartedLocationUpdatesAsync(task))await stopInternal();else update(null);return;}
 if(!ids.includes(saved.orderId)){await stopInternal();return;}
 if(!await Location.hasStartedLocationUpdatesAsync(task)){await stopInternal();return;}
 update(saved.orderId);
});}
export function startTracking(id:number,token:string){return serial(async()=>{
 const {api,identity}=origins();if(!api||!identity||!nativeSessionFromToken(token))throw new Error('configuration');
 const foreground=await Location.requestForegroundPermissionsAsync();
 if(foreground.status!=='granted')throw new Error('permission');
 const background=await Location.requestBackgroundPermissionsAsync();
 if(background.status!=='granted')throw new Error('permission');
 await stopInternal();
 const saved:Saved={orderId:id,sessionId:uuid.v4(),token,api,identity};
 const {client,session}=connection(saved);
 await client.startLiveLocation(session,id,saved.sessionId);
 try{
  await SecureStore.setItemAsync(key,JSON.stringify(saved),options);
  await Location.startLocationUpdatesAsync(task,{
   accuracy:Location.Accuracy.Balanced,timeInterval:15000,distanceInterval:25,
   showsBackgroundLocationIndicator:true,
   foregroundService:{notificationTitle:'بثواني · مهمة التوصيل',notificationBody:'تتم مشاركة موقعك أثناء المهمة'},
  });
  update(id);
 }catch{
  await SecureStore.deleteItemAsync(key,options);
  try{await client.clearLiveLocation(session,id,saved.sessionId)}catch{}
  throw new Error('location');
 }
});}

// Expo must register the task at module scope, including headless launches.
TaskManager.defineTask<{locations:Location.LocationObject[]}>(task,async({data,error})=>{
 if(error||!data?.locations?.length)return;
 const saved=await read();if(!saved)return;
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
