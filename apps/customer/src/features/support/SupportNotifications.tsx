import {useEffect,useRef,useState} from 'react';
import type {Session,SupportNotificationPage} from '@bthwani/api-client';
import {Body,Button,Stack} from '@bthwani/ui-expo/components';
import type {Client} from '@bthwani/ui-expo/delivery-board';

export function SupportNotifications({client,session,onOpen,refresh}:{client:Client;session:Session;onOpen:(id:number)=>void;refresh:number}){
 const [page,setPage]=useState<SupportNotificationPage>();
 const [before,setBefore]=useState<number>();
 const [back,setBack]=useState<(number|undefined)[]>([]);
 const [version,setVersion]=useState(0);
 const [error,setError]=useState('');
 const [busy,setBusy]=useState(false);
 const writing=useRef(false);
 useEffect(()=>{
  void version;void refresh;
  let live=true;setError('');setPage(undefined);
  void client.supportNotifications(session,before).then(p=>{if(live)setPage(p)}).catch(()=>{if(live)setError('تعذّر تحميل إشعارات الدعم.')});
  return ()=>{live=false};
 },[client,session,before,version,refresh]);
 async function open(id:number,caseId:number){
  if(writing.current)return;
  writing.current=true;setBusy(true);setError('');
  try{
   await client.supportCase(session,caseId);
   onOpen(caseId);
   await client.readSupportNotification(session,id);
   setVersion(v=>v+1);
  }catch{setError('تعذّر تأكيد قراءة الإشعار. أعد المحاولة.')}
  finally{writing.current=false;setBusy(false)}
 }
 return <Stack gap="xs">
  <Button variant="ghost" disabled={busy} onPress={()=>{setBefore(undefined);setBack([]);setVersion(v=>v+1)}}>تحديث إشعارات الدعم</Button>
  {error?<Body role="alert" align="right">{error}</Body>:null}
  {page?.items.map(n=><Button key={n.id} variant="secondary" disabled={busy} onPress={()=>void open(n.id,n.caseId)}>
   {n.kind==='reply'?'رد جديد':'تم حل الحالة'} · حالة {n.caseId}
  </Button>)}
  {back.length?<Button variant="ghost" disabled={busy} onPress={()=>{setBefore(back.at(-1));setBack(v=>v.slice(0,-1))}}>الإشعارات الأحدث</Button>:null}
  {page?.more?<Button variant="ghost" disabled={busy} onPress={()=>{setBack(v=>[...v,before]);setBefore(page.items.at(-1)?.id)}}>الإشعارات الأقدم</Button>:null}
 </Stack>;
}
