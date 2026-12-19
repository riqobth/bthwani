import {useRef,useState} from 'react';
import {ServiceError,type Session} from '@bthwani/api-client';
import {Body,Button,Field,Stack} from '../../components';
import {AccountSessions} from './AccountSessions';
import type {Client} from './useDeliveryBoard';

export function PasswordPanel({client,session}:{client:Client;session:Session}){
 const [open,setOpen]=useState(false),[password,setPassword]=useState(''),[confirm,setConfirm]=useState('');
 const [shown,setShown]=useState(false),[confirmRevoke,setConfirmRevoke]=useState(false);
 const [message,setMessage]=useState(''),[busy,setBusy]=useState(false);
 const [sessionsVersion,setSessionsVersion]=useState(0);
 const mismatch=confirm.length>0&&password!==confirm;
 const writing=useRef(false);
 async function save(){
  if(writing.current||!password||password!==confirm)return;
  writing.current=true;setBusy(true);setMessage('');
  try{
   await client.changePassword(session,password);
   setMessage('تغيّرت كلمة المرور بنجاح.');setOpen(false);
  }catch(e){
   setMessage(e instanceof ServiceError&&e.status===403?'سجّل الخروج ثم ادخل مجددًا للتحقق من هويتك قبل تغيير كلمة المرور.':
    e instanceof ServiceError&&e.status===401?'انتهت الجلسة. سجّل الدخول مجددًا.':
    e instanceof ServiceError&&e.status===400?'لم يقبل مزوّد الهوية كلمة المرور. اختر كلمة مرور أقوى وحاول مجددًا.':
    'لم يتأكد تغيير كلمة المرور. سجّل الخروج وتحقق من الدخول قبل المحاولة مجددًا.');
   setOpen(false);
  }finally{setPassword('');setConfirm('');setShown(false);writing.current=false;setBusy(false)}
 }
 async function revoke(){
  if(writing.current)return;
  writing.current=true;setBusy(true);setMessage('');
  try{await client.revokeOtherSessions(session);setSessionsVersion(v=>v+1);setMessage('تم إنهاء الجلسات الأخرى. بقيت هذه الجلسة مفتوحة.')}
  catch(e){setMessage(e instanceof ServiceError&&e.status===401?'انتهت الجلسة. سجّل الدخول مجددًا.':
   'لم يتأكد إنهاء الجلسات الأخرى. تحقّق من الأجهزة قبل تكرار العملية.')}
  finally{setConfirmRevoke(false);writing.current=false;setBusy(false)}
 }
 return <Stack gap="sm" padding="md" background="surface" radius="card">
  <Button variant="ghost" expanded={open} disabled={busy} onPress={()=>{setOpen(v=>!v);setPassword('');setConfirm('');setShown(false);setMessage('')}}>تغيير كلمة المرور</Button>
  {message?<Body role="status">{message}</Body>:null}
  {open?<><Field label="كلمة المرور الجديدة" secureTextEntry={!shown} autoComplete="new-password" value={password} onChangeText={setPassword} disabled={busy}/>
   <Field label="تأكيد كلمة المرور الجديدة" secureTextEntry={!shown} autoComplete="new-password" value={confirm} onChangeText={setConfirm} disabled={busy} error={mismatch?'كلمتا المرور غير متطابقتين.':undefined}/>
   <Button variant="ghost" disabled={busy} onPress={()=>setShown(v=>!v)}>{shown?"إخفاء كلمة المرور":"إظهار كلمة المرور"}</Button>
   <Button disabled={busy||!password||password!==confirm} onPress={()=>void save()}>حفظ كلمة المرور</Button></>:null}
  {confirmRevoke?<Stack gap="sm">
   <Body>سيتم إنهاء جميع الجلسات الأخرى لحسابك. هل تريد المتابعة؟</Body>
   <Button variant="danger" disabled={busy} onPress={()=>void revoke()}>تأكيد إنهاء الجلسات الأخرى</Button>
   <Button variant="ghost" disabled={busy} onPress={()=>setConfirmRevoke(false)}>إلغاء</Button>
  </Stack>:<Button variant="ghost" disabled={busy} onPress={()=>setConfirmRevoke(true)}>إنهاء الجلسات الأخرى</Button>}
  <AccountSessions client={client} session={session} refreshSignal={sessionsVersion}/>
 </Stack>;
}
