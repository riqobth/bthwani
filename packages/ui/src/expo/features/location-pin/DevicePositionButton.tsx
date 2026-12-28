import {useEffect,useRef,useState} from 'react';
import {isStoreDiscoveryPoint,type StoreDiscoveryPoint} from '@bthwani/api-client';
import {Body,Button,Stack} from '../../components/primitives';
import {requestDevicePosition} from './device-position';
import {localSimulation} from '../../development/local-simulation';

export function DevicePositionButton({disabled,onLocation,label='استخدام موقع الجهاز'}:{
 disabled?:boolean;onLocation:(point:StoreDiscoveryPoint)=>void;label?:string;
}){
 const generation=useRef(0),running=useRef(false);
 const [busy,setBusy]=useState(false),[message,setMessage]=useState('');
 useEffect(()=>()=>{generation.current++},[]);
 async function locate(){
  if(disabled||running.current)return;
  const current=++generation.current;
  running.current=true;setBusy(true);setMessage('');
  try{
   const point=await requestDevicePosition();
   if(current!==generation.current)return;
   if(point===null)setMessage('لم يُسمح باستخدام الموقع. يمكنك المتابعة دون تحديده.');
   else if(isStoreDiscoveryPoint(point))onLocation(point);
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
