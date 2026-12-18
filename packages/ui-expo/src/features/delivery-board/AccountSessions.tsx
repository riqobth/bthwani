import {useEffect,useState,useRef} from 'react';
import type {AccountSessionPage,Session} from '@bthwani/api-client';
import {Body,Button,Stack} from '../../components';
import {useProductDateTime} from '../../date-time/provider';
import type {Client} from './useDeliveryBoard';

export function AccountSessions({client,session}:{client:Client;session:Session}){
 const format=useProductDateTime();
 const [open,setOpen]=useState(false),[tokens,setTokens]=useState<(string|undefined)[]>([undefined]);
 const [page,setPage]=useState<AccountSessionPage>(),[error,setError]=useState(''),[notice,setNotice]=useState('');
 const [attempt,setAttempt]=useState(0),[selected,setSelected]=useState<string>(),[busy,setBusy]=useState(false);
 const writing=useRef(false);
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
 return <Stack gap="sm">
  <Button variant="ghost" expanded={open} disabled={busy} onPress={()=>{setOpen(!open);load([undefined]);setNotice('')}}>عرض الجلسات الأخرى</Button>
  {open?<>
   {notice?<Body role="status" align="right">{notice}</Body>:null}
   {!page&&!error?<Body role="status" align="right">جارٍ تحميل الجلسات.</Body>:null}
   {error?<Body role="alert" align="right">{error}</Body>:null}
   {page?.items.length===0?<Body align="right">لا توجد جلسات أخرى في هذه الصفحة.</Body>:null}
   {page?.items.map(item=><Stack key={item.id} gap="xs" padding="sm" radius="card" background="surface">
    <Body align="right">آخر تحقق {format(item.authenticatedAt)}</Body>
    <Body align="right">تنتهي {format(item.expiresAt)}</Body>
    {selected===item.id?<><Body align="right">هل تريد إنهاء هذه الجلسة؟</Body>
     <Button variant="danger" disabled={busy} onPress={()=>void revoke(item.id)}>تأكيد إنهاء الجلسة</Button>
     <Button variant="ghost" disabled={busy} onPress={()=>setSelected(undefined)}>إلغاء</Button></>:
     <Button variant="ghost" disabled={busy} onPress={()=>setSelected(item.id)}>إنهاء هذه الجلسة</Button>}
   </Stack>)}
   <Stack gap="xs">
    {tokens.length>1?<Button variant="ghost" disabled={busy} onPress={()=>load(tokens.slice(0,-1))}>الصفحة السابقة</Button>:null}
    {page?.next?<Button variant="ghost" disabled={busy} onPress={()=>load([...tokens,page.next])}>جلسات تالية</Button>:null}
    <Button variant="ghost" disabled={busy} onPress={()=>load([undefined])}>تحديث الجلسات</Button>
   </Stack>
  </>:null}
 </Stack>;
}
