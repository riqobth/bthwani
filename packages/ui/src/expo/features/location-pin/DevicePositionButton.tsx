import {useEffect,useRef,useState} from 'react';
import {isStoreDiscoveryPoint,type StoreDiscoveryPoint} from '@bthwani/api-client';
import {Body,Button,Stack} from '../../components/primitives';
import {requestDevicePosition} from './device-position';
import {freshDevicePosition,type DevicePositionSnapshot} from './device-position-types';
import {localSimulation} from '../../development/local-simulation';
export {requestDevicePosition} from './device-position';

export function DevicePositionButton({disabled,onLocation,label='استخدام موقع الجهاز',deniedMessage='لم يُسمح باستخدام الموقع. يمكنك المتابعة دون تحديده.'}:{
 disabled?:boolean;onLocation:(point:StoreDiscoveryPoint,snapshot:DevicePositionSnapshot)=>void;label?:string;deniedMessage?:string;
}){
 const generation=useRef(0),running=useRef(false);
 const [busy,setBusy]=useState(false),[message,setMessage]=useState('');
 useEffect(()=>()=>{generation.current++},[]);
 async function locate(){
  if(disabled||running.current)return;
  const current=++generation.current;
  running.current=true;setBusy(true);setMessage('');
  try{
   const snapshot=await requestDevicePosition();
   if(current!==generation.current)return;
   if(snapshot===null)setMessage(deniedMessage);
   else if(isStoreDiscoveryPoint(snapshot.point)&&freshDevicePosition(snapshot,Date.now()))onLocation(snapshot.point,snapshot);
   else setMessage('تعذّر تحديد موقع صالح. أعد المحاولة.');
  }catch{
   if(current===generation.current)setMessage('تعذّر تحديد الموقع. أعد المحاولة أو استخدم خيارًا آخر.');
  }finally{
   if(current===generation.current){running.current=false;setBusy(false)}
  }
 }
 return <Stack gap="xs">
  <Button variant="secondary" disabled={disabled||busy} onPress={()=>void locate()}>{busy?'جارٍ تحديد الموقع…':
   localSimulation?'استخدام موقع تجريبي':label}</Button>
  {message?<Body role="status" color="muted">{message}</Body>:null}
 </Stack>;
}
