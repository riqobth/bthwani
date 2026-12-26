import {defaultStoreAppearance,type PublicStoreMedia,type StoreMediaKind,type PublishedStore,type StoreAppearance,type HandoverMethod} from '@bthwani/api-client';
import {StoreHeader} from '@bthwani/ui-expo/store-header';
import {Body,Button,Row,Stack} from '@bthwani/ui-expo/components';
import {useState,type ReactNode} from 'react';
import {Modal,Pressable,View} from 'react-native';
import {Image} from 'expo-image';
import {useDesignTheme} from '@bthwani/ui-expo/theme';
import {StoreFulfillment} from './StoreFulfillment';
import {StoreMapAction} from './StoreMapAction';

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

export function StoreOverview({store,appearance,media,mediaImageUri,onRetry,mediaFailed,onMediaRetry,onSearch,handoverMethod,onHandoverMethodChange,handoverDisabled,mapNavigation=false,children}:{store:PublishedStore;appearance?:StoreAppearance;
 media?:PublicStoreMedia;mediaImageUri?:(id:number,kind:StoreMediaKind,digest:string)=>string;onRetry?:()=>void;mediaFailed?:boolean;onMediaRetry?:()=>void;onSearch?:()=>void;handoverMethod?:HandoverMethod;onHandoverMethodChange?:(method:HandoverMethod)=>void;handoverDisabled?:boolean;mapNavigation?:boolean;children?:ReactNode}){
 const theme=useDesignTheme();
 const [failedCover,setFailedCover]=useState<string>();
 const [expandedCover,setExpandedCover]=useState<string>();
 const cover=media?.cover&&mediaImageUri?mediaImageUri(store.id,'cover',media.cover.digest):undefined;
 const logo=media?.logo&&mediaImageUri?mediaImageUri(store.id,'logo',media.logo.digest):undefined;
 return <>
  <Stack radius="panel" background="surface" padding="md" gap="sm" borderWidth={1} borderColor="border">
   {cover&&failedCover!==cover?<Pressable accessibilityRole="button" accessibilityLabel="تكبير صورة غلاف المتجر"
    onPress={()=>setExpandedCover(cover)}>
    <Image source={{uri:cover}} accessibilityLabel={media?.cover?.alt||store.name} contentFit="cover" cachePolicy="none"
     onError={()=>setFailedCover(cover)} style={{width:'100%',aspectRatio:2.8,maxHeight:260,borderRadius:16}}/>
   </Pressable>:null}
   {cover?<Modal visible={expandedCover===cover} transparent animationType="fade" onRequestClose={()=>setExpandedCover(undefined)}>
    <View accessibilityViewIsModal style={{flex:1,backgroundColor:theme.overlay,justifyContent:'center',padding:20,gap:16}}>
     <Image source={{uri:cover}} accessibilityLabel={media?.cover?.alt||store.name} contentFit="contain" cachePolicy="none"
      style={{width:'100%',height:'65%'}}/>
     <Button onPress={()=>setExpandedCover(undefined)}>إغلاق الصورة</Button>
    </View>
   </Modal>:null}
   {mediaFailed||(cover&&failedCover===cover)?<Button variant="ghost" onPress={()=>{setFailedCover(undefined);onMediaRetry?.()}}>إعادة تحميل صور المتجر</Button>:null}
   <Stack gap="sm">
     <StoreHeader name={store.name} subtitle={`${store.activity} · ${store.city}`}
      appearance={appearance??defaultStoreAppearance} logoUri={logo} logoAlt={media?.logo?.alt}/>
     {onSearch?<Button compact variant="secondary" onPress={onSearch}>البحث في المنتجات</Button>:null}
     {onRetry?<Button variant="ghost" onPress={onRetry}>إعادة تحميل المظهر</Button>:null}
     <StoreFulfillment store={store} method={handoverMethod} onMethodChange={onHandoverMethodChange} disabled={handoverDisabled}/>
     <StoreMapAction store={store} preview={!mapNavigation}/>
   </Stack>
   {children?<Row flexWrap="wrap" alignItems="center" gap="sm">{children}</Row>:null}
   {store.scheduleEnabled?<StoreHours hours={store.weeklyHours}/>:null}
  </Stack>
 </>;
}
