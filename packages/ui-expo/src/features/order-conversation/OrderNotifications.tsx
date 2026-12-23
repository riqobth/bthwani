import {useEffect,useState} from 'react';
import type {Session,OrderMessageNotifications,OrderMessageHistory} from '@bthwani/api-client';
import {useProductDateTime} from '../../date-time/provider';
import {Badge,Banner,Body,Button,Card,EmptyState,Row,Skeleton,Stack} from '../../components';
import type {Client} from '../delivery-board';

type Props={
 client:Client;session:Session;storeId?:number;onOpen:(id:number)=>void;busy?:boolean;
};
export function OrderNotifications(props:Props){
 const formatDate=useProductDateTime();
 return <Stack gap="sm"><UnreadOrderNotifications {...props}/><NotificationHistory {...props} formatDate={formatDate}/></Stack>;
}
function UnreadOrderNotifications({client,session,storeId,onOpen,busy=false}:Props){
 const [before,setBefore]=useState<number>();
 const [back,setBack]=useState<(number|undefined)[]>([]);
 const [version,setVersion]=useState(0);
 const [read,setRead]=useState<{key:string;client:Client;session:Session;storeId?:number;page:OrderMessageNotifications|'unavailable'}>();
 const key=`${String(before??'newest')}:${version}`;
 const page=read?.key===key&&read.client===client&&read.session===session&&read.storeId===storeId?read.page:undefined;
 // biome-ignore lint/correctness/useExhaustiveDependencies: Pagination belongs to the authorized scope.
 useEffect(()=>{setBefore(undefined);setBack([])},[client,session,storeId]);
 useEffect(()=>{
  let live=true;
  let timer:ReturnType<typeof setTimeout>|undefined;
  async function load(){
   try{
    const result=await client.messageNotifications(session,storeId,before);
    if(!live)return;
    setRead({key,client,session,storeId,page:result});
   }catch{
    if(!live)return;
    setRead({key,client,session,storeId,page:'unavailable'});
   }
   if(live&&before===undefined)timer=setTimeout(()=>void load(),12000);
  }
  void load();
  return ()=>{live=false;if(timer!==undefined)clearTimeout(timer)};
 },[client,session,storeId,before,key]);
 if(page===undefined)return null;
 if(page==='unavailable')return <Card padding="md" gap="xs">
  <Banner tone="warning" role="alert">تعذّر تحميل إشعارات الرسائل.</Banner>
  <Button variant="ghost" onPress={()=>setVersion(n=>n+1)}>إعادة قراءة الإشعارات</Button>
 </Card>;
 if(!page.items.length&&!back.length)return null;
 return <Card padding="md" gap="sm" testID="order-message-notifications">
  <Row justifyContent="space-between" alignItems="center" flexWrap="wrap" gap="xs">
   <Body emphasis="strong">رسائل الطلبات غير المقروءة</Body>
   <Badge tone="accent">{page.items.length}</Badge>
  </Row>
  {page.items.map(item=><Row key={item.orderId} justifyContent="space-between" alignItems="center" gap="sm" flexWrap="wrap">
   <Button flex={1} variant="tonal" disabled={busy} onPress={()=>onOpen(item.orderId)}>
    طلب رقم {item.orderId} · رسائل غير مقروءة {item.count}
   </Button>
   <Badge tone="warning">{item.count}</Badge>
  </Row>)}
  <Row gap="sm" flexWrap="wrap">
   {back.length?<Button variant="ghost" onPress={()=>{setBefore(back.at(-1));setBack(v=>v.slice(0,-1))}}>الإشعارات الأحدث</Button>:null}
   {page.more?<Button onPress={()=>{const last=page.items.at(-1)?.latestId;if(last!==undefined){setBack(v=>[...v,before]);setBefore(last)}}}>الإشعارات الأقدم</Button>:null}
  </Row>
 </Card>;
}

function NotificationHistory({client,session,storeId,onOpen,busy=false,formatDate}:Props & {formatDate:(value:string)=>string}){
 const [open,setOpen]=useState(false);
 const [before,setBefore]=useState<number>();
 const [back,setBack]=useState<(number|undefined)[]>([]);
 const [version,setVersion]=useState(0);
 const [read,setRead]=useState<{key:string;client:Client;session:Session;storeId?:number;page:OrderMessageHistory|'unavailable'}>();
 const key=`${String(before??'newest')}:${version}`;
 const page=read?.key===key&&read.client===client&&read.session===session&&read.storeId===storeId?read.page:undefined;
 // biome-ignore lint/correctness/useExhaustiveDependencies: Pagination belongs to the authorized scope.
 useEffect(()=>{setBefore(undefined);setBack([])},[client,session,storeId]);
 useEffect(()=>{
  if(!open)return;
  let live=true;
  void client.messageHistory(session,storeId,before).then(
   result=>{if(live)setRead({key,client,session,storeId,page:result})},
   ()=>{if(live)setRead({key,client,session,storeId,page:'unavailable'})}
  );
  return ()=>{live=false};
 },[open,client,session,storeId,before,key]);
 return <Card padding="md" gap="sm" testID="order-notification-history">
  <Button variant="ghost" expanded={open} onPress={()=>{
   setOpen(v=>!v);setBefore(undefined);setBack([]);setVersion(n=>n+1);
  }}>{open?'إغلاق سجل إشعارات الرسائل':'سجل إشعارات الرسائل'}</Button>
  {open?<Stack gap="sm">
   {page===undefined?<Stack gap="xs">
    <Body role="status">جارٍ تحميل السجل…</Body>
    <Skeleton height={38} radius="control"/>
    <Skeleton height={38} radius="control"/>
   </Stack>:
    page==='unavailable'?<Banner tone="warning" role="alert">تعذّر تحميل سجل الإشعارات.</Banner>:
    !page.items.length?<EmptyState title="لا توجد إشعارات رسائل في السجل."/>:
    page.items.map(item=><Row key={item.id} justifyContent="space-between" alignItems="center" gap="sm" flexWrap="wrap">
     <Button flex={1} variant={item.read?'secondary':'tonal'} disabled={busy} onPress={()=>onOpen(item.orderId)}>
      { `طلب رقم ${item.orderId} · ${item.read?'مقروءة':'غير مقروءة'} · ${formatDate(item.sentAt)}` }
     </Button>
     <Badge tone={item.read?'neutral':'accent'}>{item.read?'مقروءة':'جديدة'}</Badge>
    </Row>)}
   <Row gap="sm" flexWrap="wrap">
    <Button variant="ghost" onPress={()=>setVersion(n=>n+1)}>تحديث السجل</Button>
    {back.length?<Button variant="ghost" onPress={()=>{setBefore(back.at(-1));setBack(v=>v.slice(0,-1))}}>الإشعارات الأحدث</Button>:null}
    {page&&page!=='unavailable'&&page.more?<Button onPress={()=>{
     const last=page.items.at(-1)?.id;
     if(last!==undefined){setBack(v=>[...v,before]);setBefore(last)}
    }}>الإشعارات الأقدم</Button>:null}
   </Row>
  </Stack>:null}
 </Card>;
}
