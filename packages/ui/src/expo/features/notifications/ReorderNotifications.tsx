import type {ProductClient,ReorderAlert,Session} from '@bthwani/api-client';
import {ServiceError} from '@bthwani/api-client';
import {useCallback,useEffect,useRef,useState} from 'react';
import {Badge,Banner,Body,Button,Card,Row,Stack} from '../../components/primitives';
import {useNotificationRead} from './useNotificationRead';

export function ReorderNotifications({client,session,storeId,busy=false,onOpen}:{
 client:ProductClient;session:Session;storeId:number;busy?:boolean;onOpen:(alert:ReorderAlert)=>void;
}){
 const [before,setBefore]=useState<number>();
 const [back,setBack]=useState<(number|undefined)[]>([]);
 const [version,setVersion]=useState(0);
 const [opening,setOpening]=useState<number>();
 const [message,setMessage]=useState('');
 const generation=useRef(0);
 const lock=useRef(false);
 const read=useCallback(()=>client.reorderNotifications(session,storeId,before),[client,session,storeId,before]);
 const result=useNotificationRead(read,version);
 const page=result?.kind==='ready'?result.value:undefined;
 // biome-ignore lint/correctness/useExhaustiveDependencies: The scope owns pagination and pending opens.
 useEffect(()=>{
  generation.current++;setBefore(undefined);setBack([]);setOpening(undefined);setMessage('');lock.current=false;
  return ()=>{generation.current++};
 },[client,session,storeId]);
 async function open(alert:ReorderAlert){
  if(busy||lock.current)return;
  const current=generation.current;lock.current=true;setOpening(alert.id);setMessage('');
  try{
   // Recheck access and the active episode even when it was previously read.
   const currentAlert=await client.readReorderNotification(session,storeId,alert.id);
   if(current===generation.current)onOpen(currentAlert);
  }catch(error){
   if(current!==generation.current)return;
   setMessage(error instanceof ServiceError&&[401,403,404,409].includes(error.status)?
    'تغيّر التنبيه أو لم يعد متاحًا. حُدّثت الإشعارات.':'تعذّر تأكيد فتح التنبيه. أعد المحاولة.');
   setVersion(n=>n+1);
  }finally{if(current===generation.current){lock.current=false;setOpening(undefined)}}
 }
 return <Card padding="md" gap="sm" testID="reorder-notifications">
  <Body emphasis="strong">تنبيهات إعادة الطلب</Body>
  {message?<Banner tone="info" role="status">{message}</Banner>:null}
  {result?.kind==='unavailable'?<>
   <Banner tone="warning" role="alert">تعذّر قراءة تنبيهات المخزون المصرح بها.</Banner>
   <Button variant="ghost" onPress={()=>setVersion(n=>n+1)}>إعادة قراءة تنبيهات المخزون</Button>
  </>:!page?<Body role="status">جارٍ تحميل تنبيهات المخزون.</Body>:
   !page.items.length?<Body>لا توجد تنبيهات إعادة طلب نشطة.</Body>:
   page.items.map(alert=><Stack key={alert.id} gap="xs">
    <Row alignItems="center" gap="xs" flexWrap="wrap">
     <Body emphasis="strong">{alert.title} · {alert.locationName}</Body>
     <Badge tone={alert.read?'neutral':'warning'}>{alert.read?'مقروء':'جديد'}</Badge>
    </Row>
    <Body>المتاح {alert.availableQty} {alert.unit} · الحد {alert.threshold} {alert.unit}</Body>
    <Button variant="secondary" disabled={busy||opening!==undefined} onPress={()=>void open(alert)}>
     فتح مخزون {alert.title} · {alert.locationName}
    </Button>
   </Stack>)}
  <Row gap="sm" flexWrap="wrap">
   {back.length?<Button variant="ghost" onPress={()=>{setBefore(back.at(-1));setBack(v=>v.slice(0,-1))}}>التنبيهات الأحدث</Button>:null}
   {page?.next?<Button variant="ghost" onPress={()=>{setBack(v=>[...v,before]);setBefore(page.next??undefined)}}>التنبيهات الأقدم</Button>:null}
  </Row>
 </Card>;
}
