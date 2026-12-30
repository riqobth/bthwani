import {useEffect,useState} from 'react';
import {AppState,Platform} from 'react-native';
import {useProductDateTime} from '@bthwani/ui/date-time';
import type {productClient,Session} from '@bthwani/api-client';
import {Banner,Body,Button,Stack} from '@bthwani/ui/components';

type Props={
 client:ReturnType<typeof productClient>;
 session:Session;
 storeId:number;
 grantId:number;
};

export function StoreSupportReadHistory(props:Props){
 return <History key={`${props.client.context(props.session)}:${props.storeId}:${props.grantId}`} {...props}/>;
}

function History({client,session,storeId,grantId}:Props){
 const formatDate=useProductDateTime();
 const [open,setOpen]=useState(false);
 const [cursors,setCursors]=useState<(number|undefined)[]>([undefined]);
 const [revision,setRevision]=useState(0);
 const [page,setPage]=useState<Awaited<ReturnType<typeof client.storeSupportReadHistory>>>();
 const [failed,setFailed]=useState(false);
 const [loading,setLoading]=useState(false);
 const cursor=cursors[cursors.length-1];
 useEffect(()=>{
  function clear(){setOpen(false);setPage(undefined);setCursors([undefined]);setFailed(false)}
  if(Platform.OS==='web'){
   const onVisibility=()=>{if(document.visibilityState!=='visible')clear()};
   document.addEventListener('visibilitychange',onVisibility);
   return ()=>document.removeEventListener('visibilitychange',onVisibility);
  }
  const subscription=AppState.addEventListener('change',state=>{if(state!=='active')clear()});
  return ()=>subscription.remove();
 },[]);
 // biome-ignore lint/correctness/useExhaustiveDependencies: Revision explicitly retries the current page.
 useEffect(()=>{
  if(!open)return;
  let live=true;
  setPage(undefined);setFailed(false);setLoading(true);
  void client.storeSupportReadHistory(session,storeId,grantId,cursor)
   .then(result=>{if(live)setPage(result)})
   .catch(()=>{if(live)setFailed(true)})
   .finally(()=>{if(live)setLoading(false)});
  return ()=>{live=false};
 },[client,session,storeId,grantId,cursor,open,revision]);
 return <Stack gap="xs">
  <Button variant="ghost" expanded={open} onPress={()=>{
   if(open){setPage(undefined);setCursors([undefined]);}
   setOpen(v=>!v);
  }}>سجل قراءة بيانات المتجر</Button>
  {open?<>
   {loading?<Body>جارٍ تحميل سجل القراءة…</Body>:null}
   {failed?<><Banner tone="warning" role="status">تعذّر تحميل سجل القراءة.</Banner>
    <Button variant="secondary" onPress={()=>setRevision(v=>v+1)}>إعادة المحاولة</Button></>:null}
   {page?<>
    {page.reads.length? page.reads.map(read=><Stack key={read.id} gap="xs" padding="sm" background="surface" radius="card">
     <Body>{`حالة #${read.caseId} · موظف الدعم #${read.supportPersonId}`}</Body>
     <Body>{formatDate(read.recordedAt)}</Body>
    </Stack>):<Body>لم تُسجّل أي قراءة لهذا التفويض.</Body>}
    {cursors.length>1?<Button variant="ghost" onPress={()=>setCursors(v=>v.slice(0,-1))}>الصفحة السابقة</Button>:null}
    {page.nextId!==null?<Button variant="ghost" onPress={()=>{
     const next=page.nextId;
     if(next!==null)setCursors(v=>[...v,next]);
    }}>قراءات أقدم</Button>:null}
   </>:null}
  </>:null}
 </Stack>;
}
