import {useCallback,useEffect,useLayoutEffect,useRef,useState} from 'react';
import {AppState} from 'react-native';
import {ServiceError,type ProductClient as Client,type Session} from '@bthwani/api-client';
import {useProductDateTime} from '../../date-time/provider';
import {Badge,Banner,Body,Button,Card,EmptyState,Row,Skeleton,Stack} from '../../components/primitives';
import {useNotificationRead} from '../notifications/useNotificationRead';

type Props={
 client:Client;session:Session;storeId?:number;onOpen:(id:number)=>void;onMessageOpen?:(id:number)=>void;onAttentionOpen?:(id:number)=>void;busy?:boolean;
};
export function OrderNotifications(props:Props){
 const formatDate=useProductDateTime();
 const messageProps={...props,onOpen:props.onMessageOpen??props.onOpen};
 return <Stack gap="sm"><OrderAttentionNotifications {...props}/><UnreadOrderNotifications {...messageProps}/><NotificationHistory {...messageProps} formatDate={formatDate}/></Stack>;
}

function OrderAttentionNotifications({client,session,storeId,onOpen,onAttentionOpen,busy=false}:Props){
 const date=useProductDateTime();
 const [open,setOpen]=useState(false);
 const [before,setBefore]=useState<number>();
 const [back,setBack]=useState<(number|undefined)[]>([]);
 const [version,setVersion]=useState(0);
 const [opening,setOpening]=useState(false);
 const [error,setError]=useState('');
 const epoch=useRef(0),active=useRef(true),writing=useRef(false);
 // biome-ignore lint/correctness/useExhaustiveDependencies: Fence an in-flight read when the authorized scope changes.
 useLayoutEffect(()=>{
  active.current=AppState.currentState!=='background'&&AppState.currentState!=='inactive';
  const sub=AppState.addEventListener('change',state=>{
   active.current=state==='active';epoch.current++;writing.current=false;
   setOpening(false);setError('');
   if(!active.current){setOpen(false);setBefore(undefined);setBack([])}
  });
  return ()=>{active.current=false;epoch.current++;writing.current=false;sub.remove()};
 },[client,session,storeId]);
 // biome-ignore lint/correctness/useExhaustiveDependencies: Pagination belongs to the authorized scope.
 useEffect(()=>{setOpen(false);setBefore(undefined);setBack([]);setError('')},[client,session,storeId]);
 const read=useCallback(()=>storeId===undefined
  ?client.listCustomerOrderAttentionNotifications(session,before)
  :client.listMerchantOrderAttentionNotifications(session,storeId,before),[client,session,storeId,before]);
 const result=useNotificationRead(read,version);
 const page=result?.kind==='ready'?result.value:undefined;
 async function openOrder(item:NonNullable<typeof page>['items'][number]){
  if(busy||writing.current||!active.current)return;
  const current=epoch.current;
  writing.current=true;setOpening(true);setError('');
  try{
   const receipt=storeId===undefined?await client.readCustomerOrderAttentionNotification(session,item.id)
    :await client.readMerchantOrderAttentionNotification(session,storeId,item.id);
   if(receipt.orderId!==item.orderId)throw new Error('Order mismatch');
   if(active.current&&current===epoch.current){setVersion(n=>n+1);(onAttentionOpen??onOpen)(receipt.orderId)}
  }catch(error){
   if(active.current&&current===epoch.current){
    if(error instanceof ServiceError&&[401,403,404].includes(error.status)){
     setVersion(n=>n+1);setError('لم يعد إشعار المتابعة متاحًا لهذا الحساب أو الطلب. حدّث السجل للتحقق.');
    }else setError('تعذّر تأكيد قراءة الإشعار. أعد المحاولة لفتح الطلب.');
   }
  }finally{
   if(current===epoch.current){writing.current=false;setOpening(false)}
  }
 }
 const unread=page?.items.filter(item=>!item.read);
 const label=(kind:'store_reminder'|'pickup_ready')=>kind==='store_reminder'?'تذكير بالرد على الطلب':'الطلب جاهز للاستلام';
 const rows=open?page?.items:unread;
 return <Card padding="md" gap="sm" testID="order-attention-notifications">
  {!open&&unread?.length?<Body emphasis="strong">إشعارات متابعة الطلبات الجديدة</Body>:null}
  {result?.kind==='unavailable'?<Banner tone="warning" role="alert">
   {result.denied?'لم يعد سجل المتابعة متاحًا لهذا الحساب.':'تعذّر تحميل إشعارات المتابعة.'}
  </Banner>:null}
  {open&&result===undefined?<Body role="status">جارٍ تحميل سجل المتابعة…</Body>:null}
  {open&&page&&!page.items.length?<EmptyState title="لا توجد إشعارات متابعة في السجل."/>:null}
  {rows?.map(item=><Row key={item.id} justifyContent="space-between" alignItems="center" gap="sm" flexWrap="wrap">
   <Button flex={1} variant={item.read?'secondary':'tonal'} disabled={busy||opening}
    onPress={()=>void openOrder(item)}>
    {`${label(item.kind)} · طلب رقم ${item.orderId} · ${date(item.createdAt)}`}
   </Button>
   <Badge tone={item.read?'neutral':'accent'}>{item.read?'مقروء':'جديد'}</Badge>
  </Row>)}
  {error?<Banner tone="warning" role="alert">{error}</Banner>:null}
  <Button variant="ghost" expanded={open} onPress={()=>{
   setOpen(v=>!v);setBefore(undefined);setBack([]);setVersion(n=>n+1);
  }}>{open?'إغلاق سجل متابعة الطلبات':'سجل إشعارات متابعة الطلبات'}</Button>
  {open?<Row gap="sm" flexWrap="wrap">
   <Button variant="ghost" onPress={()=>setVersion(n=>n+1)}>تحديث السجل</Button>
   {back.length?<Button variant="ghost" onPress={()=>{setBefore(back.at(-1));setBack(v=>v.slice(0,-1))}}>الإشعارات الأحدث</Button>:null}
   {page?.more?<Button onPress={()=>{const last=page.items.at(-1)?.id;if(last!==undefined){setBack(v=>[...v,before]);setBefore(last)}}}>الإشعارات الأقدم</Button>:null}
  </Row>:null}
 </Card>;
}
function UnreadOrderNotifications({client,session,storeId,onOpen,busy=false}:Props){
 const [before,setBefore]=useState<number>();
 const [back,setBack]=useState<(number|undefined)[]>([]);
 const [version,setVersion]=useState(0);
 const read=useCallback(()=>client.messageNotifications(session,storeId,before),[client,session,storeId,before]);
 const result=useNotificationRead(read,version);
 const page=result?.kind==='ready'?result.value:undefined;
 // biome-ignore lint/correctness/useExhaustiveDependencies: Pagination belongs to the authorized scope.
 useEffect(()=>{setBefore(undefined);setBack([])},[client,session,storeId]);
 if(result?.kind==='unavailable')return <Card padding="md" gap="xs">
  <Banner tone="warning" role="alert">تعذّر تحميل إشعارات الرسائل.</Banner>
  <Button variant="ghost" onPress={()=>setVersion(n=>n+1)}>إعادة قراءة الإشعارات</Button>
 </Card>;
 if(page===undefined)return null;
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
 const read=useCallback(()=>client.messageHistory(session,storeId,before),[client,session,storeId,before]);
 const result=useNotificationRead(read,version,open);
 const page=result?.kind==='ready'?result.value:undefined;
 // biome-ignore lint/correctness/useExhaustiveDependencies: Pagination belongs to the authorized scope.
 useEffect(()=>{setBefore(undefined);setBack([])},[client,session,storeId]);
 return <Card padding="md" gap="sm" testID="order-notification-history">
  <Button variant="ghost" expanded={open} onPress={()=>{
   setOpen(v=>!v);setBefore(undefined);setBack([]);setVersion(n=>n+1);
  }}>{open?'إغلاق سجل إشعارات الرسائل':'سجل إشعارات الرسائل'}</Button>
  {open?<Stack gap="sm">
   {result?.kind==='unavailable'?<Banner tone="warning" role="alert">تعذّر تحميل سجل الإشعارات.</Banner>:
    page===undefined?<Stack gap="xs">
    <Body role="status">جارٍ تحميل السجل…</Body>
    <Skeleton height={38} radius="control"/>
    <Skeleton height={38} radius="control"/>
   </Stack>:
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
    {page?.more?<Button onPress={()=>{
     const last=page.items.at(-1)?.id;
     if(last!==undefined){setBack(v=>[...v,before]);setBefore(last)}
    }}>الإشعارات الأقدم</Button>:null}
   </Row>
  </Stack>:null}
 </Card>;
}
