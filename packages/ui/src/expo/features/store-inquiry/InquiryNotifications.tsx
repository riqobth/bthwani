import {useCallback,useEffect,useState} from 'react';
import type {ProductClient,Session} from '@bthwani/api-client';
import {useProductDateTime} from '../../date-time/provider';
import {Badge,Banner,Body,Button,Card,EmptyState,Row,Skeleton,Stack} from '../../components/primitives';
import {useNotificationRead} from '../notifications/useNotificationRead';

type Props={
 client:ProductClient;session:Session;storeId?:number;busy?:boolean;
 onOpen:(storeId:number,inquiryId:number)=>void;
};

export function InquiryNotifications({client,session,storeId,onOpen,busy=false}:Props){
 const [open,setOpen]=useState(false);
 const [before,setBefore]=useState<number>();
 const [back,setBack]=useState<(number|undefined)[]>([]);
 const [version,setVersion]=useState(0);
 const date=useProductDateTime();
 const read=useCallback(()=>client.inquiryNotifications(session,storeId,before),[client,session,storeId,before]);
 const result=useNotificationRead(read,version);
 const page=result?.kind==='ready'?result.value:undefined;
 const seen=new Set<number>();
 const unread=page?.items.filter(item=>{
  if(item.read||seen.has(item.inquiryId))return false;
  seen.add(item.inquiryId);return true;
 });
 // Pagination and visibility belong to the current authorized scope.
 // biome-ignore lint/correctness/useExhaustiveDependencies: Reset when the authorized scope changes.
 useEffect(()=>{setOpen(false);setBefore(undefined);setBack([])},[client,session,storeId]);
 return <Card padding="md" gap="sm" testID="inquiry-notification-history">
  {!open&&unread?.length? <Stack gap="xs">
   <Body emphasis="strong">إشعارات الاستفسارات الجديدة</Body>
   {unread.map(item=><Button key={item.id} variant="tonal" disabled={busy}
    onPress={()=>onOpen(item.storeId,item.inquiryId)}>استفسار رقم {item.inquiryId} · متجر رقم {item.storeId}</Button>)}
  </Stack>:null}
  <Button variant="ghost" expanded={open} onPress={()=>{
   setOpen(v=>!v);setBefore(undefined);setBack([]);setVersion(n=>n+1);
  }}>{open?'إغلاق سجل إشعارات الاستفسارات':'سجل إشعارات الاستفسارات'}</Button>
  {open?<Stack gap="sm">
   {result?.kind==='unavailable'?<Banner tone="warning" role="alert">
    {result.denied?'لم يعد سجل الاستفسارات متاحًا لهذا الحساب.':'تعذّر تحميل سجل إشعارات الاستفسارات.'}
   </Banner>:page===undefined?<Stack gap="xs">
    <Body role="status">جارٍ تحميل السجل…</Body>
    <Skeleton height={38} radius="control"/>
   </Stack>:!page.items.length?<EmptyState title="لا توجد إشعارات استفسارات في السجل."/>:
    page.items.map(item=><Row key={item.id} justifyContent="space-between" alignItems="center" gap="sm" flexWrap="wrap">
     <Button flex={1} variant={item.read?'secondary':'tonal'} disabled={busy} onPress={()=>onOpen(item.storeId,item.inquiryId)}>
      { `استفسار رقم ${item.inquiryId} · متجر رقم ${item.storeId} · ${date(item.sentAt)}` }
     </Button>
     <Badge tone={item.read?'neutral':'accent'}>{item.read?'مقروء':'جديد'}</Badge>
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
