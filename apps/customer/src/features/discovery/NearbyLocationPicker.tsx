import {useEffect,useState} from 'react';
import {Modal,ScrollView,View} from 'react-native';
import type {CustomerAddress,Session,productClient} from '@bthwani/api-client';
import {Body,Button,SectionTitle,Stack} from '@bthwani/ui-expo/components';
import {DevicePositionButton} from '@bthwani/ui-expo/device-position';
import {useDesignTheme} from '@bthwani/ui-expo/theme';
import {addressOrigin,stillAuthorizedOrigin,type NearbyOrigin} from './nearby-stores';
import {localSimulation} from '@bthwani/ui-expo/local-simulation';

export function NearbyLocationPicker({api,session,scope,origin,onSelect,onStale,onClose}:{
 api:ReturnType<typeof productClient>;session?:Session;scope?:string;origin:NearbyOrigin|null;
 onSelect:(origin:NearbyOrigin)=>void;onStale:()=>void;onClose:()=>void;
}){
 const theme=useDesignTheme();
 const [attempt,setAttempt]=useState(0);
 const [read,setRead]=useState<{api:typeof api;session:typeof session;scope:typeof scope;attempt:number;addresses:CustomerAddress[]|null}>();
 useEffect(()=>{
  if(!session||!scope)return;
  let live=true;
  void api.customerAddresses(session).then(addresses=>{if(live)setRead({api,session,scope,attempt,addresses})},
   ()=>{if(live)setRead({api,session,scope,attempt,addresses:null})});
  return ()=>{live=false};
 },[api,session,scope,attempt]);
 const current=read?.api===api&&read.session===session&&read.scope===scope&&read.attempt===attempt?read.addresses:undefined;
 useEffect(()=>{
  if(scope&&origin?.address&&current!==undefined&&(current===null||!stillAuthorizedOrigin(origin,current,scope)))onStale();
 },[scope,origin,current,onStale]);
 return <Modal visible transparent animationType="fade" onRequestClose={onClose}>
  <View style={{flex:1,backgroundColor:theme.overlay,alignItems:'center',justifyContent:'center',padding:16}}>
   <View accessibilityViewIsModal style={{width:'100%',maxWidth:520,maxHeight:'85%',backgroundColor:theme.surface,borderRadius:18,padding:16,gap:12}}>
    <SectionTitle>موقع ترتيب المتاجر</SectionTitle>
    <Body color="muted">نحسب المسافة التقريبية بخط مستقيم من الموقع الذي تختاره. يبقى موقعك في هذا العرض ولا يُرسل للفرز.</Body>
    <ScrollView keyboardShouldPersistTaps="handled" contentContainerStyle={{gap:8}}>
     <DevicePositionButton label="استخدام موقع الجهاز للترتيب" onLocation={point=>onSelect({scope,label:localSimulation?'موقع تجريبي':'موقع الجهاز',point})}/>
     {session&&scope?<Stack gap="xs">
      <SectionTitle>العناوين المحفوظة</SectionTitle>
      {current===undefined?<Body role="status">جارٍ تحميل العناوين…</Body>:current===null?<Stack gap="xs">
       <Body role="alert" color="warning">تعذّر تحميل العناوين المحفوظة.</Body>
       <Button variant="secondary" onPress={()=>setAttempt(n=>n+1)}>إعادة تحميل العناوين</Button>
      </Stack>:current.length===0?<Body color="muted">لا توجد عناوين محفوظة.</Body>:
       current.map(address=>{
        const choice=addressOrigin(address,scope);
        return <Button key={address.id} variant="secondary" disabled={!choice}
         selected={origin?.address?.id===address.id} onPress={()=>{if(choice)onSelect(choice)}}>
         {`${address.label} · ${address.cityName}${choice?'':' · دون نقطة متاحة'}`}
        </Button>;
       })}
     </Stack>:null}
    </ScrollView>
    <Button variant="ghost" onPress={onClose}>إغلاق</Button>
   </View>
  </View>
 </Modal>;
}
