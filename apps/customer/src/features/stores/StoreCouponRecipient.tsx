import {ServiceError,type Session,type productClient} from '@bthwani/api-client';
import {Body,Button,Stack} from '@bthwani/ui/components';
import {useDesignTheme} from '@bthwani/ui/theme';
import {useEffect,useRef,useState} from 'react';
import {Platform,Share,Text} from 'react-native';

export function StoreCouponRecipient({api,session,storeId}:{
 api:ReturnType<typeof productClient>;session:Session;storeId:number;
}){
 const theme=useDesignTheme();
 // The parent keys this view by account and Store. Invalidate pending responses
 // when that view unmounts, even if the request has already reached the server.
 const lifetime=useRef<object|null>(null);
 const [issued,setIssued]=useState<{code:string;expiresAt:string}>();
 const [open,setOpen]=useState(false);
 const [busy,setBusy]=useState(false);
 const [message,setMessage]=useState('');
 const current=issued;
 useEffect(()=>{
  const owner={};lifetime.current=owner;
  return ()=>{if(lifetime.current===owner)lifetime.current=null;};
 },[]);
 useEffect(()=>{
  if(!issued)return;
  const timer=setTimeout(()=>{
   setIssued(undefined);setMessage('انتهت صلاحية الرمز. يمكنك إصدار رمز جديد.');
  },Math.max(0,Date.parse(issued.expiresAt)-Date.now()));
  return ()=>clearTimeout(timer);
 },[issued]);
 async function issue(){
  const owner=lifetime.current;
  setBusy(true);setMessage('');
  try{
   const result=await api.issueStoreCouponRecipient(session,storeId);
   if(lifetime.current===owner)setIssued(result);
  }catch(error){
   if(lifetime.current===owner)setMessage(error instanceof ServiceError&&error.status===429?
    'انتظر قليلًا قبل طلب رمز جديد. قد يستغرق الانتظار 30 ثانية.':'تعذّر إصدار الرمز. حاول مجددًا.');
  }finally{if(lifetime.current===owner)setBusy(false);}
 }
 async function revoke(){
  const owner=lifetime.current;
  setBusy(true);setMessage('');
  try{
   await api.revokeStoreCouponRecipient(session,storeId);
   if(lifetime.current===owner){setIssued(undefined);setMessage('أُلغي الرمز.');}
  }catch{if(lifetime.current===owner)setMessage('تعذّر إلغاء الرمز. حاول مجددًا.');}
  finally{if(lifetime.current===owner)setBusy(false);}
 }
 async function share(){
  if(!current)return;
  try{
   if(Platform.OS!=='web')await Share.share({message:current.code});
   else if(typeof navigator!=='undefined'&&navigator.clipboard){await navigator.clipboard.writeText(current.code);setMessage('تم نسخ الرمز.');}
   else setMessage('حدد الرمز لنسخه يدويًا.');
  }catch{setMessage('يمكنك تحديد الرمز ونسخه يدويًا.');}
 }
 return <Stack gap="sm">
  <Stack alignItems="flex-start"><Button compact variant="ghost" expanded={open} onPress={()=>setOpen(v=>!v)}>{open?'إغلاق رمز القسيمة':'رمز قسيمة مخصصة'}</Button></Stack>
  {open?<Stack gap="sm">
   <Body color="muted">إذا عرض المتجر قسيمة لك، اطلب رمزًا مؤقتًا وشاركه معه لربط القسيمة بحسابك. لا يمنح الرمز خصمًا بمفرده.</Body>
   {current?<>
    <Text selectable style={{color:theme.text}}>{current.code}</Text>
    <Body color="muted">ينتهي الرمز في {new Date(current.expiresAt).toLocaleTimeString('ar')} ويُستخدم مرة واحدة.</Body>
    <Button disabled={busy} onPress={()=>void share()}>{Platform.OS==='web'?'نسخ الرمز':'مشاركة الرمز'}</Button>
    <Button variant="secondary" disabled={busy} onPress={()=>void revoke()}>إلغاء الرمز</Button>
   </>:<Button disabled={busy} onPress={()=>void issue()}>إصدار رمز للمتجر</Button>}
   {message?<Body role="status">{message}</Body>:null}
  </Stack>:null}
 </Stack>;
}
