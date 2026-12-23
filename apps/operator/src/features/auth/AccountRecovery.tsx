import {useEffect,useRef,useState} from 'react';
import {Alert,Button,Card,Form,Input,Space,Spin,Typography} from 'antd';
import {layout,spacing} from '@bthwani/design-tokens';
import {productClient,ServiceError,rememberRecoveryFlow,consumeRecoveryFlow,type RecoveryFlow,type RecoverySettings} from '@bthwani/api-client';

export function isOperatorRecoveryPage(){
 return window.location.pathname==='/recovery'||window.location.pathname==='/settings';
}
export function OperatorAccountRecovery(){
 const [client]=useState(()=>productClient(window.location.origin,window.location.origin,'browser'));
 const [flow,setFlow]=useState<RecoveryFlow>(),[settings,setSettings]=useState<RecoverySettings>();
 const [email,setEmail]=useState(''),[code,setCode]=useState(''),[password,setPassword]=useState(''),[confirm,setConfirm]=useState('');
 const [busy,setBusy]=useState(true),[message,setMessage]=useState(''),[done,setDone]=useState(false);
 const writing=useRef(false);
 const binding=useRef<boolean|undefined>(undefined);
 const [pendingLogout,setPendingLogout]=useState<{identityId:string;uncertain:boolean}>();
 const [uncertain,setUncertain]=useState(false);
 const isSettings=window.location.pathname==='/settings';
 useEffect(()=>{
  let active=true;
  const id=new URLSearchParams(window.location.search).get('flow');
  async function load(){
   try{
    if(isSettings){
     if(!id)throw new ServiceError(400);
     if(binding.current===undefined)binding.current=consumeRecoveryFlow(id);
     if(!binding.current)throw new ServiceError(403);
     const next=await client.recoverySettings(id);
     if(active)setSettings(next);
    }else{
     const next=id?await client.recoveryRead(id):await client.recoveryStart();
     if(!active)return;
     setFlow(next);
     if(!id)window.history.replaceState(null,'','/recovery?flow='+encodeURIComponent(next.id));
    }
   }catch{
    if(active)setMessage(isSettings?'انتهت جلسة الاستعادة أو تغيّر الحساب. ابدأ الاستعادة مجددًا.':
     'تعذّر بدء الاستعادة. إذا كنت مسجّلًا الدخول، سجّل الخروج أولًا ثم أعد المحاولة.');
   }finally{if(active)setBusy(false)}
  }
  void load();return ()=>{active=false};
 },[client,isSettings]);
 async function send(){
  if(!flow||writing.current||!email.trim())return;
  writing.current=true;setBusy(true);setMessage('');
  try{setFlow(await client.recoverySend(flow,email.trim()));setEmail('')}
  catch{setMessage('تعذّر تأكيد إرسال الرمز. ابدأ الاستعادة مجددًا إذا لم يصلك رمز.')}
  finally{writing.current=false;setBusy(false)}
 }
 async function verify(){
  if(!flow||writing.current||!/^\d{6,12}$/.test(code))return;
  writing.current=true;setBusy(true);setMessage('');
  try{
   const id=await client.recoveryVerify(flow,code);
   rememberRecoveryFlow(id);
   window.location.replace('/settings?flow='+encodeURIComponent(id));
  }catch{setMessage('تعذّر التحقق من الرمز. تحقّق منه أو ابدأ الاستعادة مجددًا.')}
  finally{setCode('');writing.current=false;setBusy(false)}
 }
 async function finishLogout(pending:{identityId:string;uncertain:boolean}){
  try{
   await client.logoutRecoveredIdentity(pending.identityId);
   setUncertain(pending.uncertain);setDone(true);setPendingLogout(undefined);setMessage('');
  }catch{setMessage('لم يتأكد إنهاء جلسة الاستعادة. أعد المحاولة قبل تسجيل الدخول.')}
 }
 async function retryLogout(){
  if(!pendingLogout||writing.current)return;
  writing.current=true;setBusy(true);setMessage('');
  try{await finishLogout(pendingLogout)}
  finally{writing.current=false;setBusy(false)}
 }
 async function save(){
  if(!settings||writing.current||!password||password!==confirm)return;
  writing.current=true;setBusy(true);setMessage('');
  let uncertain=false;
  try{await client.recoveryPassword(settings,password)}
  catch(error){
   if(error instanceof ServiceError&&error.status===400){
    try{
     setSettings(await client.recoverySettings(settings.id,settings.identityId));
     setMessage('لم يقبل مزوّد الهوية كلمة المرور. اختر كلمة مرور أقوى وحاول مجددًا.');
    }catch{
     setSettings(undefined);
     setMessage('انتهت جلسة الاستعادة أو تغيّر الحساب. ابدأ الاستعادة مجددًا.');
    }finally{
     setPassword('');setConfirm('');writing.current=false;setBusy(false);
    }
    return;
   }
   uncertain=true;
  }
  const pending={identityId:settings.identityId,uncertain};
  setPendingLogout(pending);setSettings(undefined);setPassword('');setConfirm('');
  try{await finishLogout(pending)}
  finally{writing.current=false;setBusy(false)}
 }
 return <div style={{minHeight:'100vh',display:'grid',placeItems:'center',padding:spacing.lg}}>
  <Card style={{width:'100%',maxWidth:layout.workspace.authWidth}}>
   <Space orientation="vertical" size="middle" style={{width:'100%'}}>
    <Typography.Title level={3}>{isSettings?'تعيين كلمة مرور جديدة':'استعادة الحساب'}</Typography.Title>
    {message?<Alert type="warning" showIcon title={message}/>:null}
    {busy?<Spin/>:null}
    {!busy&&!isSettings&&flow?.state==='choose_method'?<Form layout="vertical" onFinish={()=>void send()}>
     <Form.Item label="البريد الإلكتروني" htmlFor="recovery-email"><Input id="recovery-email" type="email" autoComplete="email" value={email} onChange={e=>setEmail(e.target.value)}/></Form.Item>
     <Button type="primary" htmlType="submit" disabled={!email.trim()}>إرسال رمز الاستعادة</Button>
    </Form>:null}
    {!busy&&!isSettings&&flow?.state==='sent_email'?<Form layout="vertical" onFinish={()=>void verify()}>
     <Typography.Paragraph>إذا كان البريد مرتبطًا بحساب، سيصلك رمز الاستعادة.</Typography.Paragraph>
     <Alert type="warning" showIcon title="عند التحقق من الرمز ستنتهي الجلسات الأخرى فورًا، حتى لو لم تُكمل تغيير كلمة المرور."/>
     <Form.Item label="رمز الاستعادة" htmlFor="recovery-code"><Input id="recovery-code" inputMode="numeric" autoComplete="one-time-code" value={code} onChange={e=>setCode(e.target.value)}/></Form.Item>
     <Button type="primary" htmlType="submit" disabled={!/^\d{6,12}$/.test(code)}>التحقق من الرمز</Button>
    </Form>:null}
    {!busy&&isSettings&&settings&&!done?<Form layout="vertical" onFinish={()=>void save()}>
     <Typography.Paragraph>الحساب الجاري استعادته</Typography.Paragraph><Typography.Text>{settings.email}</Typography.Text>
     <Form.Item label="كلمة المرور الجديدة" htmlFor="recovery-password"><Input.Password id="recovery-password" autoComplete="new-password" value={password} onChange={e=>setPassword(e.target.value)}/></Form.Item>
     <Form.Item label="تأكيد كلمة المرور" htmlFor="recovery-confirm" validateStatus={confirm&&confirm!==password?'error':undefined}><Input.Password id="recovery-confirm" autoComplete="new-password" value={confirm} onChange={e=>setConfirm(e.target.value)}/></Form.Item>
     <Button type="primary" htmlType="submit" disabled={!password||password!==confirm}>حفظ كلمة المرور</Button>
    </Form>:null}
    {done?<Alert type={uncertain?'warning':'success'} title={uncertain?'لم يتأكد تغيير كلمة المرور. جرّب تسجيل الدخول للتحقق.':'تم تغيير كلمة المرور. سجّل الدخول بكلمة المرور الجديدة.'}/>:null}
    {pendingLogout&&!busy?<Button type="primary" onClick={()=>void retryLogout()}>إعادة إنهاء جلسة الاستعادة</Button>:null}
    {!pendingLogout?<Button disabled={busy} onClick={()=>window.location.assign(done?'/':'/recovery')}>{done?'متابعة':'البدء من جديد'}</Button>:null}
    {!done&&!pendingLogout?<Button type="link" disabled={busy} onClick={()=>window.location.assign('/')}>العودة إلى التطبيق</Button>:null}
   </Space>
  </Card>
 </div>;
}
