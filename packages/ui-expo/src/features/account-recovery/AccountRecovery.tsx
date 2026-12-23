import {useEffect,useRef,useState} from 'react';
import { Linking,Platform,ScrollView } from 'react-native';
import { productClient,ServiceError,rememberRecoveryFlow,consumeRecoveryFlow,type RecoveryFlow,type RecoverySettings } from '@bthwani/api-client';
import {Body,Button,Field,Stack,Title} from '../../components';
import {accountRecoveryUrl} from './recovery-url';

export function isAccountRecoveryPage(){
 return Platform.OS==='web'&&typeof window!=='undefined'&&
  (window.location.pathname==='/recovery'||window.location.pathname==='/settings');
}
export function RecoveryEntry(){
 const [error,setError]=useState('');
 async function open(){
  setError('');
  if(Platform.OS==='web'){window.location.assign('/recovery');return}
  // This URL is supplied by the deployment, never by a user or a deep link.
  try{
   const url=accountRecoveryUrl(process.env.EXPO_PUBLIC_ACCOUNT_RECOVERY_URL??'');
   if(!url)throw new Error();
   await Linking.openURL(url);
  }catch{setError('تعذّر فتح صفحة الاستعادة. استخدم متصفحًا موثوقًا لفتح موقع بثواني.')}
 }
 return <Stack gap="sm"><Button variant="ghost" onPress={()=>void open()}>نسيت كلمة المرور</Button>
  {error?<Body role="alert">{error}</Body>:null}</Stack>;
}

export function AccountRecovery(){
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
  const load=async()=>{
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
  };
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
  }catch{
   setMessage('تعذّر التحقق من الرمز. تحقّق منه أو ابدأ الاستعادة مجددًا.');
  }finally{setCode('');writing.current=false;setBusy(false)}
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
    // A rejected form can carry a new CSRF token. Rebind only to the same
    // verified identity before allowing the person to correct the password.
    try{
     const refreshed=await client.recoverySettings(settings.id,settings.identityId);
     setSettings(refreshed);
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
 return <ScrollView keyboardShouldPersistTaps="handled" contentContainerStyle={{flexGrow:1,justifyContent:'center',padding:24}}>
  <Stack width="100%" maxWidth={480} alignSelf="center" gap="md" padding="lg" background="surface" radius="card">
   <Title>{isSettings?'تعيين كلمة مرور جديدة':'استعادة الحساب'}</Title>
   {message?<Body role="alert">{message}</Body>:null}
   {busy?<Body role="status">جارٍ التحقق…</Body>:null}
   {!busy&&!isSettings&&flow?.state==='choose_method'?<>
    <Field label="البريد الإلكتروني" keyboardType="email-address" autoCapitalize="none" autoComplete="email" value={email} onChangeText={setEmail}/>
    <Button variant="primary" disabled={!email.trim()} onPress={()=>void send()}>إرسال رمز الاستعادة</Button>
   </>:null}
   {!busy&&!isSettings&&flow?.state==='sent_email'?<>
    <Body>إذا كان البريد مرتبطًا بحساب، سيصلك رمز الاستعادة.</Body>
    <Body color="warning" role="alert">عند التحقق من الرمز ستنتهي الجلسات الأخرى فورًا، حتى لو لم تُكمل تغيير كلمة المرور.</Body>
    <Field label="رمز الاستعادة" keyboardType="number-pad" value={code} onChangeText={setCode}/>
    <Button variant="primary" disabled={!/^\d{6,12}$/.test(code)} onPress={()=>void verify()}>التحقق من الرمز</Button>
   </>:null}
   {!busy&&isSettings&&settings&&!done?<>
    <Body>الحساب الجاري استعادته</Body><Body>{settings.email}</Body>
    <Field label="كلمة المرور الجديدة" secureTextEntry autoComplete="new-password" value={password} onChangeText={setPassword}/>
    <Field label="تأكيد كلمة المرور" secureTextEntry autoComplete="new-password" value={confirm} onChangeText={setConfirm}
     error={confirm&&confirm!==password?'كلمتا المرور غير متطابقتين.':undefined}/>
    <Button variant="primary" disabled={!password||password!==confirm} onPress={()=>void save()}>حفظ كلمة المرور</Button>
   </>:null}
   {done?<Body role="status">{uncertain?'لم يتأكد تغيير كلمة المرور. جرّب تسجيل الدخول للتحقق.':'تم تغيير كلمة المرور. سجّل الدخول بكلمة المرور الجديدة.'}</Body>:null}
   {pendingLogout&&!busy?<Button variant="primary" onPress={()=>void retryLogout()}>إعادة إنهاء جلسة الاستعادة</Button>:null}
   {!pendingLogout?<Button variant="ghost" disabled={busy} onPress={()=>window.location.assign(done?'/':'/recovery')}>{done?'متابعة':'البدء من جديد'}</Button>:null}
   {!done&&!pendingLogout?<Button variant="ghost" disabled={busy} onPress={()=>window.location.assign('/')}>العودة إلى التطبيق</Button>:null}
  </Stack>
 </ScrollView>;
}
