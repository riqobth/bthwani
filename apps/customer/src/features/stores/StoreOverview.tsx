import type {PublishedStore,StoreAppearance} from '@bthwani/api-client';
import {StoreHeader} from '@bthwani/ui-expo/store-header';
import {Body,Button,Row,SectionTitle,Stack} from '@bthwani/ui-expo/components';
import {useState,type ReactNode} from 'react';
import {Image,useWindowDimensions} from 'react-native';
import {StoreFulfillment} from './StoreFulfillment';

const bakeryIllustration=require('../../../assets/market-illustration.png');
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

export function StoreOverview({store,appearance,onRetry,children}:{store:PublishedStore;appearance?:StoreAppearance;onRetry?:()=>void;children?:ReactNode}){
 const {width}=useWindowDimensions();
 const wide=width>=1100;
 return <>
  <Stack radius="panel" background="surface" padding="lg" gap="md" borderWidth={1} borderColor="border">
   <Stack flexDirection={wide?'row':'column'} gap="md" {...(wide?{alignItems:'center'}:{})}>
    <Stack flex={1} gap="sm">
     {appearance?<StoreHeader name={store.name} subtitle={store.activity+' · '+store.city}
      appearance={appearance}/>:<Stack gap="xs"><SectionTitle>{store.name}</SectionTitle>
       <Body color="muted">{store.activity} · {store.city}</Body>
       {onRetry?<Button variant="ghost" onPress={onRetry}>إعادة تحميل المظهر</Button>:null}
      </Stack>}
     <Body color="muted">{store.address}</Body>
     <StoreFulfillment store={store}/>
    </Stack>
    {/مخبز|مخابز|فرن|أفران/.test(store.activity)?<Image source={bakeryIllustration} resizeMode="cover"
     accessibilityLabel="صورة توضيحية للمخبوزات" style={{width:wide?260:'100%',height:110,borderRadius:14}}/>:null}
   </Stack>
   {children?<Row flexWrap="wrap" gap="sm">{children}</Row>:null}
   {store.scheduleEnabled?<StoreHours hours={store.weeklyHours}/>:null}
  </Stack>
 </>;
}
