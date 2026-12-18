import {useEffect,useState} from 'react';
import {useWindowDimensions,View} from 'react-native';
import type {productClient,Session,StoreOrderActivity as Activity} from '@bthwani/api-client';
import {Body,Button,SectionTitle,Stack} from '@bthwani/ui-expo/components';
import {useProductDateTime} from '@bthwani/ui-expo/date-time';

const labels={pending:'بانتظار القبول',accepted:'قيد التحضير',ready:'جاهز للتسليم',
 completed:'مكتمل',cancelled:'ملغي',rejected:'مرفوض'} as const;

export function StoreOrderActivity({client,session,storeId}:{client:ReturnType<typeof productClient>;session:Session;storeId:number}){
 const formatDate=useProductDateTime();
 const {width,fontScale}=useWindowDimensions();
 const [revision,setRevision]=useState(0);
 const [read,setRead]=useState<{client:typeof client;session:Session;storeId:number;revision:number;data:Activity|null}>();
 const current=read?.client===client&&read.session===session&&read.storeId===storeId&&read.revision===revision?read:undefined;
 useEffect(()=>{
  let live=true;
  const publish=(data:Activity|null)=>{if(live)setRead({client,session,storeId,revision,data})};
  void client.storeOrderActivity(session,storeId).then(publish,()=>publish(null));
  return ()=>{live=false};
 },[client,session,storeId,revision]);
 const data=current?.data;
 return <Stack testID="merchant-store-order-activity" background="surface" radius="control" padding="lg" gap="md">
  <SectionTitle>نشاط الطلبات خلال آخر 7 أيام</SectionTitle>
  {!current?<Body role="status">جارٍ تحميل نشاط الطلبات…</Body>:data===null?
   <Body role="alert" color="warning">تعذّرت قراءة نشاط الطلبات.</Body>:data?<>
    <Body color="muted">من {formatDate(data.from)} إلى {formatDate(data.until)}</Body>
    <Body emphasis="strong">إجمالي الطلبات {Object.values(data.counts).reduce((sum,n)=>sum+n,0)}</Body>
    <Stack flexDirection="row" flexWrap="wrap" gap="sm">
     {(Object.keys(labels) as (keyof typeof labels)[]).map(key=>
      <View key={key} testID={'activity-status-'+key} style={{width:width/Math.max(1,fontScale)<360?'100%':'48%'}}>
       <Stack borderWidth={1} borderColor="border" radius="control" padding="sm" gap="xs">
        <Body color="muted">{labels[key]}</Body>
        <SectionTitle>{data.counts[key]}</SectionTitle>
       </Stack>
      </View>)}
    </Stack>
    <Body color="muted">التصنيف حسب الحالة الحالية للطلبات المنشأة خلال الفترة.</Body>
   </>:null}
  <Button compact variant="ghost" disabled={!current} onPress={()=>setRevision(n=>n+1)}>تحديث نشاط الطلبات</Button>
 </Stack>;
}
