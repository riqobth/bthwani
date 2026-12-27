import {useEffect,useState} from 'react';
import {Banner,Body,Button,SectionTitle,Stack} from '@bthwani/ui-expo/components';
import type {productClient,SetStoreAvailabilityInput,StoreAvailability} from '@bthwani/api-client';

type Props={
 client:ReturnType<typeof productClient>|null;
 availability:StoreAvailability;
 busy:boolean;
 onSave:(input:SetStoreAvailabilityInput)=>void;
};

export function StoreCityHoursPolicyPanel({client,availability,busy,onSave}:Props){
 const [cities,setCities]=useState<Awaited<ReturnType<NonNullable<Props['client']>['listCityOperatingHours']>>|null>(null);
 const [failed,setFailed]=useState(false);
 const [attempt,setAttempt]=useState(0);
 const [city,setCity]=useState(availability.platformCityId);
 const [policy,setPolicy]=useState(availability.outsidePlatformHoursPolicy);
 useEffect(()=>{
  void attempt;
  if(!client)return;
  let current=true;setFailed(false);setCities(null);
  void client.listCityOperatingHours().then(value=>{if(current)setCities(value)},()=>{if(current)setFailed(true)});
  return ()=>{current=false};
 },[client,attempt]);
 const changed=city!==availability.platformCityId||policy!==availability.outsidePlatformHoursPolicy;
 return <Stack gap="sm" borderTopWidth={1} borderColor="border" padding="sm">
  <SectionTitle>ساعات المنصة في مدينة المتجر</SectionTitle>
  <Body color="muted">اختر المدينة التي تخضع لها الطلبات عند إغلاق المنصة. يسري الاختيار على الطلبات الجديدة.</Body>
  {!availability.platformCityId?<Banner tone="warning">اختر مدينة المتجر لحماية الطلبات عند تفعيل جداول المدن.</Banner>:null}
  {failed?<><Body role="alert">تعذر تحميل المدن.</Body><Button variant="secondary" onPress={()=>setAttempt(n=>n+1)}>إعادة تحميل المدن</Button></>:
   !cities?<Body role="status">جارٍ تحميل المدن…</Body>:
   cities.length===0?<Body color="muted">لا توجد مدن متاحة.</Body>:
   cities.map(item=><Button key={item.cityId} variant="secondary" selected={city===item.cityId} disabled={busy}
    onPress={()=>setCity(item.cityId)}>{item.cityName} · {item.countryCode}</Button>)}
  <Button variant="secondary" selected={policy==='delivery_only'} disabled={busy} onPress={()=>setPolicy('delivery_only')}>إيقاف التوصيل فقط خارج ساعات المنصة</Button>
  <Button variant="secondary" selected={policy==='all_orders'} disabled={busy} onPress={()=>setPolicy('all_orders')}>إيقاف جميع الطلبات خارج ساعات المنصة</Button>
  <Button disabled={busy||!changed||!city||!cities?.some(item=>item.cityId===city)} onPress={()=>{
   if(!city)return;
   onSave({acceptingOrders:availability.acceptingOrders,pauseReason:availability.pauseReason,
    pickupEnabled:availability.pickupEnabled,deliveryEnabled:availability.deliveryEnabled,
    revision:availability.revision,platformCityId:city,outsidePlatformHoursPolicy:policy});
  }}>حفظ مدينة المتجر وسياسة الإغلاق</Button>
 </Stack>;
}
