import {useEffect,useRef,useState} from 'react';
import {Alert,Button,Space,Typography} from 'antd';
import type {AccountSessionPage,productClient,Session} from '@bthwani/api-client';

function displayTime(value:string){
 return new Intl.DateTimeFormat('ar-YE',{timeZone:'Asia/Aden',dateStyle:'medium',timeStyle:'short'}).format(new Date(value));
}
export function AccountSessions({client,session,refreshSignal=0}:{client:ReturnType<typeof productClient>;session:Session;refreshSignal?:number}){
 const [open,setOpen]=useState(false),[tokens,setTokens]=useState<(string|undefined)[]>([undefined]);
 const [page,setPage]=useState<AccountSessionPage>(),[error,setError]=useState(''),[notice,setNotice]=useState('');
 const [attempt,setAttempt]=useState(0),[selected,setSelected]=useState<string>(),[busy,setBusy]=useState(false);
 const writing=useRef(false);
 const lastRefresh=useRef(refreshSignal);
 const token=tokens[tokens.length-1];
 // biome-ignore lint/correctness/useExhaustiveDependencies: attempt explicitly refreshes the same page.
 useEffect(()=>{
  if(!open)return;
  let active=true;
  void client.accountSessions(session,token).then(value=>{if(active)setPage(value)},()=>{
   if(active)setError('تعذّر تحميل الجلسات. أعد المحاولة.');
  });
  return ()=>{active=false};
 },[client,session,open,token,attempt]);
 useEffect(()=>{
  if(refreshSignal===lastRefresh.current)return;
  lastRefresh.current=refreshSignal;
  if(!open)return;
  setPage(undefined);setError('');setSelected(undefined);setTokens([undefined]);setAttempt(n=>n+1);
 },[refreshSignal,open]);
 function load(next:(string|undefined)[]){
  setPage(undefined);setError('');setSelected(undefined);setTokens(next);setAttempt(n=>n+1);
 }
 async function revoke(id:string){
  if(writing.current)return;
  writing.current=true;setBusy(true);setNotice('');
  try{await client.revokeAccountSession(session,id);setNotice('تم إنهاء الجلسة المحددة.')}
  catch{setNotice('لم يتأكد إنهاء الجلسة. راجع القائمة قبل إعادة المحاولة.')}
  finally{writing.current=false;setBusy(false);load([undefined])}
 }
 return <Space orientation="vertical">
  <Button disabled={busy} onClick={()=>{setOpen(!open);load([undefined]);setNotice('')}}>عرض الجلسات الأخرى</Button>
  {open?<>
   {notice?<Alert type="info" title={notice}/>:null}
   {!page&&!error?<Typography.Text>جارٍ تحميل الجلسات.</Typography.Text>:null}
   {error?<Alert type="error" title={error}/>:null}
   {page?.items.length===0?<Typography.Text>لا توجد جلسات أخرى في هذه الصفحة.</Typography.Text>:null}
   {page?.items.map(item=><Space key={item.id} orientation="vertical">
    <Typography.Text>آخر تحقق {displayTime(item.authenticatedAt)}</Typography.Text>
    <Typography.Text>تنتهي {displayTime(item.expiresAt)}</Typography.Text>
    {selected===item.id?<><Typography.Text>هل تريد إنهاء هذه الجلسة؟</Typography.Text>
     <Button danger disabled={busy} onClick={()=>void revoke(item.id)}>تأكيد إنهاء الجلسة</Button>
     <Button disabled={busy} onClick={()=>setSelected(undefined)}>إلغاء</Button></>:
     <Button disabled={busy} onClick={()=>setSelected(item.id)}>إنهاء هذه الجلسة</Button>}
   </Space>)}
   {tokens.length>1?<Button disabled={busy} onClick={()=>load(tokens.slice(0,-1))}>الصفحة السابقة</Button>:null}
   {page?.next?<Button disabled={busy} onClick={()=>load([...tokens,page.next])}>جلسات تالية</Button>:null}
   <Button disabled={busy} onClick={()=>load([undefined])}>تحديث الجلسات</Button>
  </>:null}
 </Space>;
}
