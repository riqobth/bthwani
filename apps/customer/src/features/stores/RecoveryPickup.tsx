import type {PickupSelection,PublishedStore} from '@bthwani/api-client';
import {Body,Button,Stack} from '@bthwani/ui-expo/components';
import {useEffect,useState} from 'react';

export function RecoveryPickup({api,storeId,selection,central}:{
 api:{publicStore:(id:number)=>Promise<PublishedStore>};storeId:number;selection?:PickupSelection;central?:{name:string;city:string;address:string};
}){
 const [attempt,setAttempt]=useState(0);
 const [result,setResult]=useState<{key:string;store?:PublishedStore}>();
 const key=storeId+':'+attempt;
 useEffect(()=>{
  let active=true;
  void api.publicStore(storeId).then(store=>{if(active)setResult({key,store})},()=>{if(active)setResult({key})});
  return ()=>{active=false};
 },[api,storeId,key]);
 const store=result?.key===key?result.store:undefined;
 const branch=store?.pickupLocations?.find(location=>location.branchId===selection?.branchId&&location.revision===selection?.revision);
 if(result?.key!==key)return <Body role="status">جارٍ التحقق من موقع الاستلام المحفوظ.</Body>;
 if(!store)return <Stack gap="xs">
  <Body role="alert" color="warning">تعذر التحقق من موقع الاستلام الحالي.</Body>
  <Button variant="secondary" onPress={()=>setAttempt(n=>n+1)}>إعادة التحقق من موقع الاستلام</Button>
 </Stack>;
 if(central){
  const current=central.name===store.name&&central.city===store.city&&central.address===store.address;
  return <Stack gap="xs"><Body>{'الاستلام من المتجر · '+central.name+' · '+central.city+' — '+central.address}</Body>
   {!current?<Body role="alert" color="warning">تغيّر عنوان الاستلام المحفوظ. استعلم عن نتيجة المحاولة أو أنهها قبل مراجعة طلب جديد.</Body>:null}
  </Stack>;
 }
 if(selection&&!branch)return <Body role="alert" color="warning">تغيّر فرع الاستلام المحفوظ أو لم يعد متاحًا. استعلم عن نتيجة المحاولة أو أنهها قبل مراجعة طلب جديد.</Body>;
 return <Body>{branch?'الاستلام · '+branch.name+' · '+branch.cityName+' — '+branch.serviceAreaName+' · '+branch.address:
  'الاستلام من المتجر · '+store.name+' · '+store.city+' — '+store.address}</Body>;
}
