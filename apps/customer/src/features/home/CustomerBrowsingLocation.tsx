import {useCustomerNotifications} from '../discovery/useCustomerNotifications';
import {useEffect,useState} from 'react';
import {Modal,ScrollView,View} from 'react-native';
import {router} from 'expo-router';
import type {ActiveServiceArea,CustomerAddress,Session} from '@bthwani/api-client';
import type { ProductClient as Client } from '@bthwani/api-client';
import {Body,Button,SectionTitle,} from '@bthwani/ui/components';
import {useDesignTheme} from '@bthwani/ui/theme';
import {CustomerNavigation,type CustomerPage} from './CustomerNavigation';
import type {CustomerServiceKey} from './customer-service-selection';
import {serviceCities,visibleBrowsingLocation,type BrowsingLocation} from './browsing-location';

type LocationRead={
 scope:string|undefined;attempt:number;
 areas:ActiveServiceArea[]|null;addresses:CustomerAddress[]|null;
};

export function CustomerBrowsingHeader({client,session,scope,page,cartCount,currentService,onSelectService,location,onChange,accountSectionOpen,mapBackground=false}:{
 client:Client;session:Session|undefined;scope:string|undefined;page:CustomerPage;cartCount:number;
 currentService:CustomerServiceKey;onSelectService:(service:CustomerServiceKey)=>void;
 location:BrowsingLocation|null;onChange:(location:BrowsingLocation|null)=>void;accountSectionOpen?:boolean;mapBackground?:boolean;
}){
 const theme=useDesignTheme();
 const notifications=useCustomerNotifications(client,session,scope);
 const selected=visibleBrowsingLocation(location,scope);
 const [open,setOpen]=useState(false);
 const [attempt,setAttempt]=useState(0);
 const [read,setRead]=useState<LocationRead>();
 const [notice,setNotice]=useState('');
 // biome-ignore lint/correctness/useExhaustiveDependencies: close the picker on account changes.
 useEffect(()=>{setOpen(false)},[scope]);
 useEffect(()=>{
  if(!open)return;
  let live=true;
  void Promise.allSettled([
   client.listActiveServiceAreas(),
   session&&scope?client.customerAddresses(session):Promise.resolve([] as CustomerAddress[]),
  ]).then(([areas,addresses])=>{
   if(!live)return;
   setRead({scope,attempt,areas:areas.status==='fulfilled'?areas.value:null,
    addresses:addresses.status==='fulfilled'?addresses.value:null});
  });
  return ()=>{live=false};
 },[client,session,scope,open,attempt]);
 const current=read&&read.scope===scope&&read.attempt===attempt?read:undefined;
 useEffect(()=>{
  if(location?.address&&(!session||(scope!==undefined&&location.address.scope!==scope))){onChange(null);return}
  if(!open||!location||!current?.areas)return;
  const area=current.areas.find(item=>item.serviceAreaId===location.area?.serviceAreaId);
  const available=location.city?current.areas.some(item=>item.cityId===location.city?.cityId):!!area;
  if(!available||(location.address&&area&&current.addresses!==null&&
   !current.addresses.some(item=>item.id===location.address?.id&&item.serviceAreaActive&&item.serviceAreaId===area.serviceAreaId))){
   onChange(null);setNotice('لم يعد الموقع المحدد متاحًا. اختر موقعًا جديدًا.');
  }
 },[location,session,scope,open,current,onChange]);
 function choose(next:BrowsingLocation|null){
  onChange(next);setOpen(false);
  if(page!=='account'&&page!=='home')router.replace({pathname:'/',params:{browse:'1'}});
 }
 const label=selected?
  selected.city?`${selected.city.cityName} · كل مناطق التوصيل`:
   selected.address?`${selected.address.label} · ${selected.area.cityName}`:
    `${selected.area.cityName} · ${selected.area.serviceAreaName}`:'اختر الموقع';
 return <>
  <CustomerNavigation page={page} cartCount={cartCount} currentService={currentService} onSelectService={onSelectService}
   notificationCount={notifications?.offerCount??0} operationalNotifications={notifications?.operational??false} locationLabel={label} accountSectionOpen={accountSectionOpen}
   showBrowsingLocation={currentService==='shopping'} mapBackground={mapBackground}
   onOpenLocation={()=>{setNotice('');setAttempt(n=>n+1);setOpen(true)}}/>
  <Modal visible={open} transparent animationType="fade" onRequestClose={()=>setOpen(false)}>
   <View style={{flex:1,backgroundColor:theme.overlay,alignItems:'center',justifyContent:'center',padding:16}}>
    <View accessibilityViewIsModal style={{width:'100%',maxWidth:560,maxHeight:'85%',backgroundColor:theme.surface,borderRadius:18,padding:16,gap:12}}>
     <SectionTitle>موقع التصفح</SectionTitle>
     <Body color="muted">اختر مدينة أو منطقة لعرض المتاجر التي توصل إليها. يبقى عنوان الطلب من اختيارك عند الدفع.</Body>
     {notice?<Body role="alert" color="warning">{notice}</Body>:null}
     <ScrollView keyboardShouldPersistTaps="handled" contentContainerStyle={{gap:8}}>
      {!current?<Body role="status">جارٍ تحميل المواقع…</Body>:<>
       {current.areas===null?<Body role="alert" color="warning">تعذر تحميل مناطق التوصيل.</Body>:null}
       {scope&&current.addresses===null?<Body role="alert" color="warning">تعذر تحميل العناوين المحفوظة.</Body>:null}
       {(current.areas===null||(scope&&current.addresses===null))?
        <Button variant="secondary" onPress={()=>setAttempt(n=>n+1)}>إعادة تحميل المواقع</Button>:null}
       {scope&&current.addresses?.length?<SectionTitle>العناوين المحفوظة</SectionTitle>:null}
       {scope?current.addresses?.map(address=>{
        const area=current.areas?.find(item=>item.serviceAreaId===address.serviceAreaId);
        const usable=address.serviceAreaActive&&!!area;
        return <Button key={address.id} variant="secondary" selected={selected?.address?.id===address.id}
         disabled={!usable} onPress={()=>{if(area&&scope)choose({area,address:{id:address.id,label:address.label,scope}})}}>
         {`${address.label} · ${address.cityName} — ${address.serviceAreaName}${usable?'':' · خارج النطاق'}`}
        </Button>
       }):null}
       {!scope?<Button variant="ghost" onPress={()=>{setOpen(false);router.replace({pathname:'/',params:{account:'1'}})}}>الدخول لاستخدام العناوين المحفوظة</Button>:null}
       {current.areas?.length?<SectionTitle>مدن التوصيل</SectionTitle>:null}
       {current.areas?serviceCities(current.areas).map(city=><Button key={city.cityId} variant="secondary"
        selected={selected?.city?.cityId===city.cityId} onPress={()=>choose({city})}>{city.cityName}</Button>):null}
       {current.areas?<SectionTitle>مناطق التوصيل</SectionTitle>:null}
       {current.areas?.length===0?<Body color="muted">لا توجد مناطق توصيل متاحة حاليًا.</Body>:null}
       {current.areas?.map(area=><Button key={area.serviceAreaId} variant="secondary"
        selected={!selected?.address&&selected?.area?.serviceAreaId===area.serviceAreaId}
        onPress={()=>choose({area})}>{`${area.cityName} — ${area.serviceAreaName}`}</Button>)}
      </>}
     </ScrollView>
     {selected?<Button variant="ghost" onPress={()=>choose(null)}>إلغاء تحديد الموقع</Button>:null}
     <Button variant="secondary" onPress={()=>setOpen(false)}>إغلاق اختيار الموقع</Button>
    </View>
   </View>
  </Modal>
 </>;
}
