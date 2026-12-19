import {AccountSessions} from './AccountSessions';
import {useRef,useState} from 'react';
import {Alert,Button,Card,Form,Input,Space} from 'antd';
import {ServiceError,type productClient,type Session} from '@bthwani/api-client';

export function PasswordPanel({client,session}:{client:ReturnType<typeof productClient>;session:Session}){
 const [password,setPassword]=useState(''),[confirm,setConfirm]=useState('');
 const [confirmRevoke,setConfirmRevoke]=useState(false);
 const [message,setMessage]=useState(''),[busy,setBusy]=useState(false);
 const [sessionsVersion,setSessionsVersion]=useState(0);
 const mismatch=confirm.length>0&&password!==confirm;
 const writing=useRef(false);
 async function save(){
  if(writing.current||!password||password!==confirm)return;
  writing.current=true;setBusy(true);setMessage('');
  try{await client.changePassword(session,password);setMessage('تغيّرت كلمة المرور بنجاح.')}
  catch(e){
   setMessage(e instanceof ServiceError&&e.status===403?'سجّل الخروج ثم ادخل مجددًا للتحقق من هويتك.':
    e instanceof ServiceError&&e.status===401?'انتهت الجلسة. سجّل الدخول مجددًا.':
    e instanceof ServiceError&&e.status===400?'لم يقبل مزوّد الهوية كلمة المرور. اختر كلمة مرور أقوى.':
    'لم يتأكد التغيير. سجّل الخروج وتحقق من الدخول قبل إعادة المحاولة.');
  }finally{setPassword('');setConfirm('');writing.current=false;setBusy(false)}
 }
 async function revoke(){
  if(writing.current)return;
  writing.current=true;setBusy(true);setMessage('');
  try{await client.revokeOtherSessions(session);setSessionsVersion(v=>v+1);setMessage('تم إنهاء الجلسات الأخرى. بقيت هذه الجلسة مفتوحة.')}
  catch(e){setMessage(e instanceof ServiceError&&e.status===401?'انتهت الجلسة. سجّل الدخول مجددًا.':
   'لم يتأكد إنهاء الجلسات الأخرى. تحقّق من الأجهزة قبل تكرار العملية.')}
  finally{setConfirmRevoke(false);writing.current=false;setBusy(false)}
 }
 return <Card title="أمان الحساب"><Space orientation="vertical" style={{width:'100%'}}>
  {message?<Alert title={message} type="info"/>:null}
  <Form layout="vertical" onFinish={()=>void save()}>
   <Form.Item label="كلمة المرور الجديدة" htmlFor="new-password"><Input.Password id="new-password" autoComplete="new-password"
    value={password} onChange={e=>setPassword(e.target.value)} disabled={busy}/></Form.Item>
   <Form.Item label="تأكيد كلمة المرور الجديدة" htmlFor="confirm-password" validateStatus={mismatch?'error':undefined} help={mismatch?'كلمتا المرور غير متطابقتين.':undefined}><Input.Password id="confirm-password" autoComplete="new-password"
    value={confirm} onChange={e=>setConfirm(e.target.value)} disabled={busy}/></Form.Item>
   <Button type="primary" htmlType="submit" loading={busy} disabled={!password||password!==confirm}>حفظ كلمة المرور</Button>
  </Form>
  {confirmRevoke?<Space orientation="vertical">
   <span>سيتم إنهاء جميع الجلسات الأخرى لحسابك. هل تريد المتابعة؟</span>
   <Button danger disabled={busy} onClick={()=>void revoke()}>تأكيد إنهاء الجلسات الأخرى</Button>
   <Button disabled={busy} onClick={()=>setConfirmRevoke(false)}>إلغاء</Button>
  </Space>:<Button disabled={busy} onClick={()=>setConfirmRevoke(true)}>إنهاء الجلسات الأخرى</Button>}
  <AccountSessions client={client} session={session} refreshSignal={sessionsVersion}/>
 </Space></Card>;
}
