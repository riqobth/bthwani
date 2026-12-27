import {useCallback,useEffect,useLayoutEffect,useRef,useState} from 'react';
import {AppState} from 'react-native';
import {ServiceError,type Session} from '@bthwani/api-client';
import {Badge,Banner,Button,Card,EmptyState,Row,Skeleton,Stack} from '@bthwani/ui-expo/components';
import {useProductDateTime} from '@bthwani/ui-expo/date-time';
import type { ProductClient as Client } from '@bthwani/api-client';
import {notificationReadFailure,useNotificationRead} from '@bthwani/ui-expo/notification-read';

export function SupportNotifications({client,session,onOpen,refresh,parentBusy,navigationRevision,onScopeDenied}:{
 client:Client;session:Session;onOpen:(id:number)=>boolean;refresh:number;parentBusy:boolean;navigationRevision:()=>number;onScopeDenied:()=>void;
}){
 const dateTime=useProductDateTime();
 const [history,setHistory]=useState(false);
 const [before,setBefore]=useState<number>();
 const [back,setBack]=useState<(number|undefined)[]>([]);
 const [version,setVersion]=useState(0);
 const [readError,setReadError]=useState('');
 const [busy,setBusy]=useState(false);
 const writing=useRef<symbol|null>(null);
 const active=useRef(true);
 const epoch=useRef(0);
 const read=useCallback(()=>history?client.supportNotificationHistory(session,before):client.supportNotifications(session,before),[client,session,before,history]);
 const result=useNotificationRead(read,`${version}:${refresh}`);
 const page=result?.kind==='ready'?result.value:undefined;
 const error=result?.kind==='unavailable'?'تعذّر تحميل إشعارات الدعم.':'';
 useLayoutEffect(()=>{
  if(result?.kind==='unavailable'&&result.denied)onScopeDenied();
 },[result,onScopeDenied]);
 // biome-ignore lint/correctness/useExhaustiveDependencies: A changed parent scope or revision cancels pending navigation.
 useLayoutEffect(()=>{
  // Parent navigation supersedes a pending notification open.
  writing.current=null;setBusy(false);
 },[refresh,client,session]);
 useEffect(()=>{
  active.current=AppState.currentState!=='background'&&AppState.currentState!=='inactive';
  const sub=AppState.addEventListener('change',state=>{
   active.current=state==='active';epoch.current++;writing.current=null;setBusy(false);setReadError('');
  });
  return ()=>{active.current=false;epoch.current++;sub.remove()};
 },[]);
 async function open(id:number,caseId:number){
  if(writing.current||parentBusy)return;
  const current=epoch.current,nav=navigationRevision(),operation=Symbol();
  writing.current=operation;setBusy(true);setReadError('');
  const currentOpen=()=>active.current&&current===epoch.current&&nav===navigationRevision();
  try{
   try{await client.supportCase(session,caseId)}
   catch(error){
    if(currentOpen()){
     const failure=notificationReadFailure(error instanceof ServiceError?error.status:undefined);
     if(failure==='scope-denied'){onScopeDenied();return}
     if(failure==='missing')setVersion(v=>v+1);
     setReadError('تعذّر فتح حالة الدعم. أعد المحاولة.');
    }
    return;
   }
   if(!currentOpen()||!onOpen(caseId))return;
   const opened=navigationRevision();
   try{await client.readSupportNotification(session,id)}
   catch(error){if(active.current&&current===epoch.current&&opened===navigationRevision()){
    if(notificationReadFailure(error instanceof ServiceError?error.status:undefined)==='scope-denied')onScopeDenied();
    else setReadError('تعذّر تأكيد قراءة الإشعار. حدّث الإشعارات للتحقق.');
   }}
   finally{if(active.current&&current===epoch.current&&opened===navigationRevision())setVersion(v=>v+1)}
  }
  finally{if(writing.current===operation){writing.current=null;if(active.current)setBusy(false)}}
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
    <Button flex={1} variant={isRead?'secondary':'tonal'} disabled={busy||parentBusy} onPress={()=>void open(n.id,n.caseId)}>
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
