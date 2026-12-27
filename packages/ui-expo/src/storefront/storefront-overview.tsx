import {type PublicStoreMedia,type StoreMediaKind,type PublishedStore,type HandoverMethod} from '@bthwani/api-client';
import {Badge,Body,Button,Row,Stack} from '../components';
import Feather from '@expo/vector-icons/Feather';
import {useState,type ReactNode} from 'react';
import {Modal,Pressable,View,useWindowDimensions} from 'react-native';
import {Image} from 'expo-image';
import {useDesignTheme} from '../theme/provider';
import {StoreFulfillment} from './storefront-fulfillment';
import {StoreMapAction} from './storefront-map-action';

const weekdays=['الأحد','الاثنين','الثلاثاء','الأربعاء','الخميس','الجمعة','السبت'];

function StoreHours({hours}:{hours:PublishedStore['weeklyHours']}){
 const [expanded,setExpanded]=useState(false);
 return <Stack gap="xs">
  <Button variant="ghost" expanded={expanded} onPress={()=>setExpanded(value=>!value)}>ساعات العمل الأسبوعية</Button>
  {expanded?<Stack gap="sm" padding="sm">
   <Body color="muted">بتوقيت عدن · تُعرض كل فترة ضمن يوم بدايتها.</Body>
   {hours.every(day=>day.length===0)?<Body>لم تُحدَّد فترات عمل.</Body>:null}
   {hours.map((day,index)=>day.length>0?<Stack key={weekdays[index]} gap="xs" padding="xs" borderTopWidth={1} borderColor="border">
    <Body emphasis="strong">{weekdays[index]}</Body>
    {[...day].sort((a,b)=>a.opensAt.localeCompare(b.opensAt,'en')).map(({opensAt,closesAt})=>{
     const endsTomorrow=closesAt==='24:00'||closesAt<opensAt;
     const closingTime=closesAt==='24:00'?'00:00':closesAt;
     const period=opensAt==='00:00'&&closesAt==='24:00'?'طوال اليوم':`من ${opensAt} إلى ${closingTime}${endsTomorrow?' من اليوم التالي':''}`;
     return <Body key={`${opensAt}-${closesAt}`}>{period}</Body>;
    })}
   </Stack>:null)}
  </Stack>:null}
 </Stack>;
}

export function StoreOverview({store,media,mediaImageUri,onRetry,onRefresh,refreshDisabled,mediaFailed,onMediaRetry,handoverMethod,onHandoverMethodChange,handoverDisabled,mapNavigation=false,shopping=false,children}:{store:PublishedStore;media?:PublicStoreMedia;mediaImageUri?:(id:number,kind:StoreMediaKind,digest:string)=>string;onRetry?:()=>void;onRefresh?:()=>void;refreshDisabled?:boolean;mediaFailed?:boolean;onMediaRetry?:()=>void;handoverMethod?:HandoverMethod;onHandoverMethodChange?:(method:HandoverMethod)=>void;handoverDisabled?:boolean;mapNavigation?:boolean;shopping?:boolean;children?:ReactNode}){
 const theme=useDesignTheme();
 const {width}=useWindowDimensions();
 const [failedCover,setFailedCover]=useState<string>();
 const [expandedCover,setExpandedCover]=useState<string>();
 const [details,setDetails]=useState(false);
 const cover=media?.cover&&mediaImageUri?mediaImageUri(store.id,'cover',media.cover.digest):undefined;
 return <>
  <Stack radius="panel" gap="sm">
   {!shopping&&cover&&failedCover!==cover?<Pressable accessibilityRole="button" accessibilityLabel="تكبير صورة غلاف المتجر"
    onPress={()=>setExpandedCover(cover)}>
    <Image source={{uri:cover}} accessibilityLabel={media?.cover?.alt||store.name} contentFit="cover" cachePolicy="none"
     onError={()=>setFailedCover(cover)} style={{width:'100%',aspectRatio:width<600?1.9:2.8,maxHeight:320,borderRadius:16}}/>
   </Pressable>:null}
   {!shopping&&cover?<Modal visible={expandedCover===cover} transparent animationType="fade" onRequestClose={()=>setExpandedCover(undefined)}>
    <View accessibilityViewIsModal style={{flex:1,backgroundColor:theme.overlay,justifyContent:'center',padding:20,gap:16}}>
     <Image source={{uri:cover}} accessibilityLabel={media?.cover?.alt||store.name} contentFit="contain" cachePolicy="none"
      style={{width:'100%',height:'65%'}}/>
     <Button onPress={()=>setExpandedCover(undefined)}>إغلاق الصورة</Button>
    </View>
   </Modal>:null}
   {mediaFailed?<View style={{alignSelf:'flex-start'}}><Button compact variant="tonal" onPress={()=>{setFailedCover(undefined);onMediaRetry?.()}}>تحديث صور المتجر</Button></View>:null}
   <Stack gap="sm" {...(shopping?{padding:"md" as const}:{})}>
     {shopping?<Row alignItems="center" justifyContent="space-between" flexWrap="wrap" gap="xs">
      <Badge tone={store.acceptingOrders&&(!store.scheduleEnabled||store.openNow)?'success':'neutral'}>
       {store.acceptingOrders&&(!store.scheduleEnabled||store.openNow)?'مفتوح للطلبات':'مغلق حاليًا'}
      </Badge>
      {children}
     </Row>:children?<Stack background="surface" radius="card" padding="sm" gap="xs">{children}</Stack>:null}
     {shopping?<Row alignItems="center" justifyContent="space-between" gap="xs">
      <Button compact touchTarget variant="ghost" expanded={details} onPress={()=>setDetails(v=>!v)}>
       {details?'إخفاء معلومات المتجر والتوصيل':'معلومات المتجر والتوصيل'}
      </Button>
      {onRefresh?<Pressable accessibilityRole="button" accessibilityLabel="تحديث المتجر والعروض" disabled={refreshDisabled} onPress={onRefresh}
       style={{width:44,height:44,alignItems:'center',justifyContent:'center'}}>
       <Feather name="refresh-cw" size={20} color={theme.accent}/>
      </Pressable>:null}
     </Row>:null}
     {onRetry?<Stack background="surface" radius="card" padding="xs"><Button variant="ghost" onPress={onRetry}>إعادة تحميل المظهر</Button></Stack>:null}
     {!shopping||details?<Stack background="surface" radius="card" padding="sm" gap="xs">
      <StoreFulfillment store={store} method={handoverMethod} onMethodChange={onHandoverMethodChange} disabled={handoverDisabled}
       compact mapAction={<StoreMapAction store={store} preview={!mapNavigation} compact/>}/>
     </Stack>:null}
   </Stack>
   {store.scheduleEnabled&&(!shopping||details)?<Stack background="surface" radius="card" padding="xs"><StoreHours hours={store.weeklyHours}/></Stack>:null}
  </Stack>
 </>;
}
