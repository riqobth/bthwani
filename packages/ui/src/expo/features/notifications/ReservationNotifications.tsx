import {useCallback,useEffect,useLayoutEffect,useRef,useState} from 'react';
import {AppState} from 'react-native';
import {ServiceError,type ProductClient as Client,type Session} from '@bthwani/api-client';
import {useProductDateTime} from '../../date-time/provider';
import {Badge,Banner,Body,Button,Card,EmptyState,Row,Stack} from '../../components/primitives';
import {useNotificationRead} from './useNotificationRead';

type Props={
 client:Client;session:Session;storeId?:number;onOpen:(reservationId:number)=>void;busy?:boolean;
};

const kindLabel=(kind:'requested'|'confirmed'|'declined'|'cancelled')=>{
 switch(kind){
  case 'requested':return 'طلب حجز جديد';
  case 'confirmed':return 'تم تأكيد الحجز';
  case 'declined':return 'تم رفض طلب الحجز';
  case 'cancelled':return 'تم إلغاء الحجز';
 }
};

export function ReservationNotifications({client,session,storeId,onOpen,busy=false}:Props){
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
  ?client.listCustomerReservationNotifications(session,before)
  :client.listMerchantReservationNotifications(session,storeId,before),[client,session,storeId,before]);
 const result=useNotificationRead(read,version);
 const page=result?.kind==='ready'?result.value:undefined;
 async function openItem(item:NonNullable<typeof page>['items'][number]){
  if(busy||writing.current||!active.current)return;
  const current=epoch.current;
  writing.current=true;setOpening(true);setError('');
  try{
   const receipt=storeId===undefined?await client.readCustomerReservationNotification(session,item.id)
    :await client.readMerchantReservationNotification(session,storeId,item.id);
   if(receipt.reservationId!==item.reservationId)throw new Error('Reservation mismatch');
   if(active.current&&current===epoch.current){setVersion(n=>n+1);onOpen(receipt.reservationId)}
  }catch(err){
   if(active.current&&current===epoch.current){
    if(err instanceof ServiceError&&[401,403,404].includes(err.status)){
     setVersion(n=>n+1);setError('لم يعد إشعار الحجز متاحًا لهذا الحساب.');
    }else setError('تعذّر تأكيد قراءة الإشعار. أعد المحاولة لفتح الحجز.');
   }
  }finally{
   if(current===epoch.current){writing.current=false;setOpening(false)}
  }
 }
 const unread=page?.items.filter(item=>!item.read);
 const rows=open?page?.items:unread;
 return <Card padding="md" gap="sm" testID="reservation-notifications">
  {!open&&unread?.length?<Body emphasis="strong">إشعارات الحجوزات الجديدة</Body>:null}
  {result?.kind==='unavailable'?<Banner tone="warning" role="alert">
   {result.denied?'لم يعد سجل إشعارات الحجوزات متاحًا لهذا الحساب.':'تعذّر تحميل إشعارات الحجوزات.'}
  </Banner>:null}
  {open&&result===undefined?<Body role="status">جارٍ تحميل سجل الحجوزات…</Body>:null}
  {open&&page&&!page.items.length?<EmptyState title="لا توجد إشعارات حجوزات في السجل."/>:null}
  {rows?.map(item=><Row key={item.id} justifyContent="space-between" alignItems="center" gap="sm" flexWrap="wrap">
   <Button flex={1} variant={item.read?'secondary':'tonal'} disabled={busy||opening}
    onPress={()=>void openItem(item)}>
    {`${kindLabel(item.kind)} · ${item.offerTitle} · ${date(item.createdAt)}`}
   </Button>
   <Badge tone={item.read?'neutral':'accent'}>{item.read?'مقروء':'جديد'}</Badge>
  </Row>)}
  {error?<Banner tone="warning" role="alert">{error}</Banner>:null}
  <Button variant="ghost" expanded={open} onPress={()=>{
   setOpen(v=>!v);setBefore(undefined);setBack([]);setVersion(n=>n+1);
  }}>{open?'إغلاق سجل إشعارات الحجوزات':'سجل إشعارات الحجوزات'}</Button>
  {open?<Row gap="sm" flexWrap="wrap">
   <Button variant="ghost" onPress={()=>setVersion(n=>n+1)}>تحديث السجل</Button>
   {back.length?<Button variant="ghost" onPress={()=>{setBefore(back.at(-1));setBack(v=>v.slice(0,-1))}}>الإشعارات الأحدث</Button>:null}
   {page?.more?<Button onPress={()=>{const last=page.items.at(-1)?.id;if(last!==undefined){setBack(v=>[...v,before]);setBefore(last)}}}>الإشعارات الأقدم</Button>:null}
  </Row>:null}
 </Card>;
}
