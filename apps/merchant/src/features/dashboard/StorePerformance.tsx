import Feather from '@expo/vector-icons/Feather';
import {useEffect,useState} from 'react';
import {AppState,Pressable,useWindowDimensions} from 'react-native';
import {radii,spacing} from '@bthwani/design-system';
import {formatMoney,type productClient,type Session,type StoreStockPriorities,type StorePerformanceDays} from '@bthwani/api-client';
import {Banner,Body,Button,Card,MetricTile,Row,SectionTitle,Skeleton,Stack} from '@bthwani/ui/components';
import {useDesignTheme} from '@bthwani/ui/theme';
import {useProductDateTime} from '@bthwani/ui/date-time';

const labels={pending:'بانتظار القبول',accepted:'قيد التحضير',ready:'جاهز للتسليم',
 completed:'مكتمل',cancelled:'ملغي',rejected:'مرفوض'} as const;
const statusFilters:Record<keyof typeof labels,'pending'|'active'|'past'>={
 pending:'pending',accepted:'active',ready:'active',completed:'past',cancelled:'past',rejected:'past',
};
const statuses=Object.keys(labels) as (keyof typeof labels)[];
const periods:StorePerformanceDays[]=[7,30];
const measuredLabels={mass:'الوزن',volume:'الحجم',length:'الطول'} as const;

type Read={client:ReturnType<typeof productClient>;session:Session;storeId:number;days:StorePerformanceDays;revision:number;data:StoreStockPriorities|null;receivedAt?:string};

export function StorePerformance({client,session,storeId,onOpenStock,onOpenOrders,busy:workspaceBusy}:{client:ReturnType<typeof productClient>;session:Session;storeId:number;onOpenStock:(id:number|'low'|'empty'|null)=>void;onOpenOrders:(filter:'all'|'active'|'pending'|'past')=>void;busy:boolean}){
 const t=useDesignTheme();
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
  let live=true,active=AppState.currentState!=='background'&&AppState.currentState!=='inactive',generation=0;
  let timer:ReturnType<typeof setTimeout>|undefined;
  function cancel(){clearTimeout(timer);timer=undefined;generation++}
  async function load(){
   cancel();
   const current=generation;
   setBusy(true);
   let data:StoreStockPriorities|null;
   try{data=await client.storeStockPriorities(session,storeId,days)}catch{data=null}
   if(!live||!active||current!==generation)return;
   setRead({client,session,storeId,days,revision,data,receivedAt:data?new Date().toISOString():undefined});
   setBusy(false);
   timer=setTimeout(()=>void load(),30000);
  }
  const subscription=AppState.addEventListener('change',state=>{
   active=state==='active';cancel();setRead(undefined);setBusy(true);
   if(active)void load();
  });
  if(active)void load();
  return ()=>{live=false;cancel();subscription.remove()};
 },[client,session,storeId,days,revision]);
 const loaded=read?.client===client&&read.session===session&&read.storeId===storeId&&read.days===days&&read.revision===revision;
 const data=loaded?read.data?.performance??null:undefined;
 const priorities=loaded?read.data?.priorities:undefined;
 const statusColumns=available<300?1:2;
 const statusRows=Array.from({length:Math.ceil(statuses.length/statusColumns)},(_,index)=>
  statuses.slice(index*statusColumns,(index+1)*statusColumns));
 const totalOrders=statuses.reduce((sum,key)=>sum+(data?.counts[key]??0),0);
 return <Card testID="merchant-store-performance" padding="lg" gap="lg">
  <Stack flexDirection={narrow?'column':'row'} alignItems={narrow?'stretch':'center'} gap="md">
   <Stack flex={1} gap="xs">
    <SectionTitle>أداء المتجر</SectionTitle>
    <Body size="caption" color="muted">{data?`من ${formatDate(data.from)} إلى ${formatDate(data.until)} (النهاية غير مشمولة، بتوقيت عدن)`:`آخر ${days} يومًا حسب تاريخ إنشاء الطلب.`}</Body>
   </Stack>
   <Stack flexDirection="row" flexWrap="wrap" gap="sm" alignItems="center">
    {periods.map(period=>
     <Button key={period} compact selected={days===period} variant={days===period?'tonal':'secondary'}
      onPress={()=>setDays(period)}>آخر {period} يومًا</Button>)}
    <Button compact variant="secondary" disabled={!loaded||busy} onPress={()=>setRevision(n=>n+1)}>تحديث أداء المتجر</Button>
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
   <Banner tone="warning" role="alert">تعذّرت قراءة أداء المتجر.</Banner>:data?<>
   {busy?<Body role="status" color="muted">جارٍ تحديث أداء المتجر…</Body>:null}
    {read?.receivedAt?<Body size="caption" color="muted">وقت استلام قراءة أداء المتجر · {formatDate(read.receivedAt)} · تُراجع تلقائيًا أثناء فتح الصفحة</Body>:null}
    <Stack gap="sm" testID="merchant-stock-priorities">
     <SectionTitle>أولويات مراجعة المخزون</SectionTitle>
     <Body size="caption" color="muted">نراجع أعلى خمسة أصناف حسب عدد الطلبات المكتملة خلال الفترة. تظهر العروض المفعّلة ذات المخزون المنخفض أو النافد، مع استبعاد الأصناف المقيسة أو المتغيرة.</Body>
     <Row gap="xs" flexWrap="wrap">
      <Button compact variant="secondary" disabled={workspaceBusy} onPress={()=>onOpenStock('empty')}>كل الأصناف النافدة</Button>
      <Button compact variant="secondary" disabled={workspaceBusy} onPress={()=>onOpenStock('low')}>كل الأصناف منخفضة المخزون</Button>
      <Button compact variant="secondary" disabled={workspaceBusy} onPress={()=>onOpenStock(null)}>مراجعة كل المخزون</Button>
     </Row>
     {!priorities?.length?<Body role="status" color="muted">لا توجد أولوية ضمن هذه الأصناف حسب القراءة الحالية.</Body>:
      priorities.map(item=><Stack key={item.itemId} gap="xs" borderTopWidth={1} borderColor="border" padding="sm">
       <Body emphasis="strong">{item.title} · {item.unit}</Body>
       <Body color="warning">{item.attention==='empty'?'المخزون نافد':'المخزون منخفض'} · المتاح {item.stockQty}</Body>
       <Body size="caption" color="muted">ورد في {item.orderCount} طلب مكتمل خلال الفترة.</Body>
       <Button compact variant="secondary" disabled={workspaceBusy} onPress={()=>onOpenStock(item.itemId)}>عرض مخزون {item.title}</Button>
      </Stack>)}
    </Stack>
    <Row flexWrap="wrap" gap="sm">
     <Stack testID="performance-total-orders" flex={1}>
      <MetricTile label="كل الطلبات" value={`إجمالي الطلبات ${totalOrders}`} tone="accent"/>
     </Stack>
     <Stack flex={1}>
      <MetricTile label="الطلبات المكتملة" value={data.counts.completed} tone={data.counts.completed>0?'success':'neutral'}/>
     </Stack>
    </Row>
    <Stack gap="sm">
     <SectionTitle>الطلبات حسب الحالة</SectionTitle>
     {statusRows.map(row=>
      <Stack key={row.join('-')} flexDirection="row" gap="sm">
       {row.map(key=>{
        const count=data.counts[key];
        const share=totalOrders>0?Math.round((count/totalOrders)*100):null;
        return <Pressable key={key} testID={`performance-status-${key}`} accessibilityRole="button"
         accessibilityLabel={`عرض ${labels[key]} (${count})`} disabled={workspaceBusy}
         onPress={()=>onOpenOrders(statusFilters[key])}
         style={({pressed})=>({flex:1,backgroundColor:pressed?t.control:t.canvas,borderWidth:1,borderColor:t.border,
          borderRadius:radii.control,padding:spacing.md,gap:spacing.xs,opacity:workspaceBusy?0.5:1})}>
         <Row alignItems="center" justifyContent="space-between" gap="xs">
          <Body size="caption" color="muted">{labels[key]}</Body>
          <Feather name="chevron-left" size={14} color={t.muted} accessible={false}/>
         </Row>
         <Row alignItems="center" justifyContent="space-between" gap="xs">
          <SectionTitle>{count}</SectionTitle>
          {share!==null?<Body size="caption" color="muted">{share}%</Body>:null}
         </Row>
        </Pressable>;
       })}
      </Stack>)}
     <Body size="caption" color="muted">التصنيف حسب الحالة الحالية للطلبات المنشأة خلال الفترة.</Body>
     <Body size="caption" color="muted">تفتح قوائم الطلبات لجميع التواريخ.</Body>
     <Row gap="xs" flexWrap="wrap">
      {data.counts.pending>0?<Button compact variant="secondary" disabled={workspaceBusy} onPress={()=>onOpenOrders('pending')}>طلبات بانتظار القبول</Button>:null}
      {data.counts.accepted+data.counts.ready>0?<Button compact variant="secondary" disabled={workspaceBusy} onPress={()=>onOpenOrders('active')}>طلبات قيد التنفيذ</Button>:null}
      {data.counts.completed+data.counts.cancelled+data.counts.rejected>0?<Button compact variant="secondary" disabled={workspaceBusy} onPress={()=>onOpenOrders('past')}>طلبات المتجر السابقة</Button>:null}
      <Button compact variant="secondary" disabled={workspaceBusy} onPress={()=>onOpenOrders('all')}>كل طلبات المتجر</Button>
     </Row>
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
     <Body size="caption" color="muted">أفضل 5 أصناف حسب عدد الطلبات المكتملة التي شملتها خلال الفترة. تظهر الكمية بوحدة كل صنف، قبل أي مرتجعات.</Body>
     {data.topItems.length===0?<Body color="muted">لا توجد أصناف في الطلبات المكتملة خلال الفترة.</Body>:
      data.topItems.map((item,index)=>
       <Stack key={`${item.itemId}|${item.title}|${item.unit}|${item.measurementKind??'count'}`} testID={`performance-top-item-${index}`}
        flexDirection="row" alignItems="center" gap="sm" borderTopWidth={1} borderColor="border" padding="sm">
        <Stack flex={1} gap="xs">
         <Body emphasis="strong">{item.title}</Body>
         <Body size="caption" color="muted">{item.orderCount} طلب · {item.unit}</Body>
         <Button compact variant="secondary" disabled={workspaceBusy} onPress={()=>onOpenStock(item.itemId)}>عرض المخزون الحالي</Button>
        </Stack>
        <Stack alignItems="flex-end" gap="xs">
         <Body emphasis="strong">{item.quantity}</Body>
         <Body size="caption" color="muted">{item.measurementKind?measuredLabels[item.measurementKind]:'الكمية'}</Body>
        </Stack>
       </Stack>)}
    </Stack>
    <Body size="caption" color="muted">تعتمد الأرقام على الطلبات المنشأة خلال الفترة وحالتها الحالية. قيمة البضاعة ليست تسوية مالية أو صافي أرباح.</Body>
   </>:null}
 </Card>;
}
