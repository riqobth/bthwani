import {useEffect,useRef,useState} from 'react';
import type {Session,SupportNotificationHistoryPage,SupportNotificationPage} from '@bthwani/api-client';
import {Badge,Banner,Button,Card,EmptyState,Row,Skeleton,Stack} from '@bthwani/ui-expo/components';
import {useProductDateTime} from '@bthwani/ui-expo/date-time';
import type {Client} from '@bthwani/ui-expo/delivery-board';

export function SupportNotifications({client,session,onOpen,refresh}:{client:Client;session:Session;onOpen:(id:number)=>void;refresh:number}){
 const dateTime=useProductDateTime();
 const [page,setPage]=useState<SupportNotificationPage|SupportNotificationHistoryPage>();
 const [history,setHistory]=useState(false);
 const [before,setBefore]=useState<number>();
 const [back,setBack]=useState<(number|undefined)[]>([]);
 const [version,setVersion]=useState(0);
 const [error,setError]=useState('');
 const [readError,setReadError]=useState('');
 const [busy,setBusy]=useState(false);
 const writing=useRef(false);
 const active=useRef(true);
 useEffect(()=>{active.current=true;return ()=>{active.current=false}},[]);
 useEffect(()=>{
  void version;void refresh;
  let live=true;setError('');setPage(undefined);
  void (history?client.supportNotificationHistory(session,before):client.supportNotifications(session,before)).then(p=>{if(live)setPage(p)}).catch(()=>{if(live)setError('تعذّر تحميل إشعارات الدعم.')});
  return ()=>{live=false};
 },[client,session,before,version,refresh,history]);
 async function open(id:number,caseId:number){
  if(writing.current)return;
  writing.current=true;setBusy(true);setReadError('');
  try{
   try{await client.supportCase(session,caseId)}
   catch{if(active.current)setReadError('تعذّر فتح حالة الدعم. أعد المحاولة.');return}
   if(!active.current)return;
   onOpen(caseId);
   try{await client.readSupportNotification(session,id)}
   catch{if(active.current)setReadError('تعذّر تأكيد قراءة الإشعار. حدّث الإشعارات للتحقق.')}
   finally{if(active.current)setVersion(v=>v+1)}
  }
  finally{writing.current=false;if(active.current)setBusy(false)}
 }
 return <Card padding="md" gap="sm">
  <Row gap="xs" flexWrap="wrap">
   <Button compact variant="ghost" disabled={busy} onPress={()=>{setReadError('');setBefore(undefined);setBack([]);setVersion(v=>v+1)}}>تحديث إشعارات الدعم</Button>
   <Button compact variant={history?'tonal':'ghost'} disabled={busy} onPress={()=>{setReadError('');setHistory(v=>!v);setBefore(undefined);setBack([])}}>{history?'الإشعارات غير المقروءة':'سجل إشعارات الدعم'}</Button>
  </Row>
  {error?<Banner tone="warning" role="alert">{error}</Banner>:null}
  {readError?<Banner tone="warning" role="alert">{readError}</Banner>:null}
  {!error&&page===undefined?<Stack gap="xs">
   <Skeleton height={38} radius="control"/>
  </Stack>:null}
  {!error&&page!==undefined&&!page.items.length?<EmptyState title={history?'لا توجد إشعارات دعم في السجل.':'لا توجد إشعارات دعم غير مقروءة.'}/>:null}
  {page?.items.map(n=>{
   const isRead='read' in n&&n.read;
   return <Row key={n.id} justifyContent="space-between" alignItems="center" gap="sm" flexWrap="wrap">
    <Button flex={1} variant={isRead?'secondary':'tonal'} disabled={busy} onPress={()=>void open(n.id,n.caseId)}>
     {n.kind==='reply'?(history?'رد الدعم':'رد جديد'):'تم حل الحالة'} · حالة {n.caseId}{isRead?' · مقروء':''} · {dateTime(n.createdAt)}
    </Button>
    <Badge tone={n.kind==='resolved'?'success':isRead?'neutral':'accent'}>
     {n.kind==='resolved'?'محلولة':isRead?'مقروء':'جديد'}
    </Badge>
   </Row>;
  })}
  <Row gap="sm" flexWrap="wrap">
   {back.length?<Button variant="ghost" disabled={busy} onPress={()=>{setBefore(back.at(-1));setBack(v=>v.slice(0,-1))}}>الإشعارات الأحدث</Button>:null}
   {page?.more?<Button variant="ghost" disabled={busy} onPress={()=>{setBack(v=>[...v,before]);setBefore(page.items.at(-1)?.id)}}>الإشعارات الأقدم</Button>:null}
  </Row>
 </Card>;
}
