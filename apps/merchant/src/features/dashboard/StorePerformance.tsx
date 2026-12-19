import {useEffect,useState} from 'react';
import {useWindowDimensions} from 'react-native';
import {formatMoney,type productClient,type Session,type StorePerformance as Performance,type StorePerformanceDays} from '@bthwani/api-client';
import {Body,Button,SectionTitle,Skeleton,Stack} from '@bthwani/ui-expo/components';
import {useProductDateTime} from '@bthwani/ui-expo/date-time';

const labels={pending:'بانتظار القبول',accepted:'قيد التحضير',ready:'جاهز للتسليم',
 completed:'مكتمل',cancelled:'ملغي',rejected:'مرفوض'} as const;
const statuses=Object.keys(labels) as (keyof typeof labels)[];
const periods:StorePerformanceDays[]=[7,30];

type Read={client:ReturnType<typeof productClient>;session:Session;storeId:number;days:StorePerformanceDays;revision:number;data:Performance|null};

export function StorePerformance({client,session,storeId}:{client:ReturnType<typeof productClient>;session:Session;storeId:number}){
 const formatDate=useProductDateTime();
 const {width,fontScale}=useWindowDimensions();
 const available=width/Math.max(1,fontScale);
 const narrow=available<640;
 const compact=available<480;
 const [days,setDays]=useState<StorePerformanceDays>(7);
 const [revision,setRevision]=useState(0);
 const [busy,setBusy]=useState(true);
 const [read,setRead]=useState<Read>();
 useEffect(()=>{
  let live=true;
  setBusy(true);
  const publish=(data:Performance|null)=>{if(live){setRead({client,session,storeId,days,revision,data});setBusy(false)}};
  void client.storePerformance(session,storeId,days).then(publish,()=>publish(null));
  return ()=>{live=false};
 },[client,session,storeId,days,revision]);
 const loaded=read?.client===client&&read.session===session&&read.storeId===storeId&&read.days===days;
 const data=loaded?read.data:undefined;
 const statusColumns=available<300?1:2;
 const statusRows=Array.from({length:Math.ceil(statuses.length/statusColumns)},(_,index)=>
  statuses.slice(index*statusColumns,(index+1)*statusColumns));
 const totalOrders=statuses.reduce((sum,key)=>sum+(data?.counts[key]??0),0);
 return <Stack testID="merchant-store-performance" background="surface" radius="control" padding="lg" gap="lg">
  <Stack flexDirection={narrow?'column':'row'} alignItems={narrow?'stretch':'center'} gap="md">
   <Stack flex={1} gap="xs">
    <SectionTitle>أداء المتجر</SectionTitle>
    <Body size="caption" color="muted">{data?`من ${formatDate(data.from)} إلى ${formatDate(data.until)}`:`آخر ${days} يومًا حسب تاريخ إنشاء الطلب.`}</Body>
   </Stack>
   <Stack flexDirection="row" flexWrap="wrap" gap="sm" alignItems="center">
    {periods.map(period=>
     <Button key={period} compact selected={days===period} variant={days===period?'tonal':'ghost'}
      onPress={()=>setDays(period)}>آخر {period} يومًا</Button>)}
    <Button compact variant="ghost" disabled={!loaded||busy} onPress={()=>setRevision(n=>n+1)}>تحديث أداء المتجر</Button>
   </Stack>
  </Stack>
  {!loaded?<Stack gap="sm">
   <Body role="status" color="muted">جارٍ تحميل أداء المتجر…</Body>
   <Stack flexDirection={compact?'column':'row'} gap="sm">
    <Stack flex={1} background="canvas" borderWidth={1} borderColor="border" radius="control" padding="md" gap="xs">
     <Skeleton width="50%" height={14}/>
     <Skeleton width="35%" height={24}/>
    </Stack>
    <Stack flex={1} background="canvas" borderWidth={1} borderColor="border" radius="control" padding="md" gap="xs">
     <Skeleton width="50%" height={14}/>
     <Skeleton width="35%" height={24}/>
    </Stack>
   </Stack>
  </Stack>:data===null?
   <Body role="alert" color="warning">تعذّرت قراءة أداء المتجر.</Body>:data?<>
    {busy?<Body role="status" color="muted">جارٍ تحديث أداء المتجر…</Body>:null}
    <Stack flexDirection={compact?'column':'row'} gap="sm">
     <Stack testID="performance-total-orders" flex={1} background="canvas" borderWidth={1} borderColor="border" radius="control" padding="md" gap="xs">
      <Body color="muted">كل الطلبات</Body>
      <SectionTitle>إجمالي الطلبات {totalOrders}</SectionTitle>
     </Stack>
     <Stack flex={1} background="canvas" borderWidth={1} borderColor="border" radius="control" padding="md" gap="xs">
      <Body color="muted">الطلبات المكتملة</Body>
      <SectionTitle>{data.counts.completed}</SectionTitle>
     </Stack>
    </Stack>
    <Stack gap="sm">
     <SectionTitle>الطلبات حسب الحالة</SectionTitle>
     {statusRows.map(row=>
      <Stack key={row.join('-')} flexDirection="row" gap="sm">
       {row.map(key=>
        <Stack key={key} flex={1} testID={`performance-status-${key}`} background="canvas" borderWidth={1} borderColor="border" radius="control" padding="md" gap="xs">
         <Body size="caption" color="muted">{labels[key]}</Body>
         <SectionTitle>{data.counts[key]}</SectionTitle>
        </Stack>)}
      </Stack>)}
     <Body size="caption" color="muted">التصنيف حسب الحالة الحالية للطلبات المنشأة خلال الفترة.</Body>
    </Stack>
    <Stack gap="sm">
     <SectionTitle>قيمة الطلبات المكتملة</SectionTitle>
     <Body size="caption" color="muted">حسب العملة، من الطلبات المكتملة المنشأة خلال الفترة. لا تشمل التوصيل أو التسوية أو المرتجعات.</Body>
     {data.completedSales.length===0?<Body color="muted">لا توجد طلبات مكتملة في الفترة.</Body>:
      data.completedSales.map(sale=>
       <Stack key={sale.currency} testID={`performance-sales-${sale.currency}`}
        background="canvas" borderWidth={1} borderColor="border" radius="control" padding="md" gap="xs">
        <Body emphasis="strong">{formatMoney(sale.totalMinor,sale.currency)}</Body>
        <Body size="caption" color="muted">{sale.orderCount} طلب مكتمل</Body>
       </Stack>)}
    </Stack>
    <Stack gap="sm">
     <SectionTitle>الأكثر طلبًا</SectionTitle>
     <Body size="caption" color="muted">أفضل 5 أصناف حسب الكمية في الطلبات المكتملة المنشأة خلال الفترة، قبل أي مرتجعات.</Body>
     {data.topItems.length===0?<Body color="muted">لا توجد أصناف في الطلبات المكتملة خلال الفترة.</Body>:
      data.topItems.map((item,index)=>
       <Stack key={`${item.itemId}|${item.title}|${item.unit}`} testID={`performance-top-item-${index}`}
        flexDirection="row" alignItems="center" gap="sm" borderTopWidth={1} borderColor="border" padding="sm">
        <Stack flex={1} gap="xs">
         <Body emphasis="strong">{item.title}</Body>
         <Body size="caption" color="muted">{item.orderCount} طلب · {item.unit}</Body>
        </Stack>
        <Stack alignItems="flex-end" gap="xs">
         <Body emphasis="strong">{item.quantity}</Body>
         <Body size="caption" color="muted">الكمية</Body>
        </Stack>
       </Stack>)}
    </Stack>
    <Body size="caption" color="muted">تعتمد الأرقام على الطلبات المنشأة خلال الفترة وحالتها الحالية. قيمة البضاعة ليست تسوية مالية أو صافي أرباح.</Body>
   </>:null}
 </Stack>;
}
