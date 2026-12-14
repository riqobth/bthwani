import { useEffect,useMemo,useState } from 'react';
import { AppState,Platform,ScrollView } from 'react-native';
import { Button,H2,Input,Paragraph,YStack,Spinner } from 'tamagui';
import { merchantClient,ServiceError,type Session,type Store,type StoreDraft } from '../src/merchant';
import { searchStores } from '../src/store-search';
import { restoreBrowserSession } from '../src/browser-session';
const nativeApi=process.env.EXPO_PUBLIC_API_URL;
const nativeIdentity=process.env.EXPO_PUBLIC_IDENTITY_URL;
export default function Merchant(){
 const [visible,setVisible]=useState(true);
 const [revision,setRevision]=useState(0);
 const [nativeSession,setNativeSession]=useState<Session|null>(null);
 useEffect(()=>{
  const hide=()=>setVisible(false);
  const resume=()=>{setRevision(n=>n+1);setVisible(true)};
  if(Platform.OS==='web'){
   const changed=()=>document.hidden?hide():resume();
   document.addEventListener('visibilitychange',changed);
   window.addEventListener('focus',resume);
   return ()=>{
    document.removeEventListener('visibilitychange',changed);
    window.removeEventListener('focus',resume);
   };
  }
  const sub=AppState.addEventListener('change',state=>state==='active'?resume():hide());
  return ()=>sub.remove();
 },[]);
 // Remount on return so pending reads cannot repopulate a different account.
 return visible?<MerchantScreen key={revision} initial={nativeSession} remember={setNativeSession}/>:null;
}
function MerchantScreen({initial,remember}:{initial:Session|null;remember:(s:Session|null)=>void}){
 const isWeb=Platform.OS==='web';
 const client=useMemo(()=>{
  try{
   if(isWeb)return typeof window==='undefined'?null:merchantClient(window.location.origin,window.location.origin,'browser');
   return nativeApi&&nativeIdentity?merchantClient(nativeApi,nativeIdentity,'native'):null;
  }catch(e){if(e instanceof ServiceError&&e.status===400)return null;throw e;}
 },[isWeb]);
 const [identifier,setIdentifier]=useState('');
 const [password,setPassword]=useState('');
 const [session,setSession]=useState<Session|null>(initial);
 const [stores,setStores]=useState<Store[]>([]);
 const [selected,setSelected]=useState<Store|null>(null);
 const [draftName,setDraftName]=useState('');
 const [pending,setPending]=useState<StoreDraft|null>(null);
 const [query,setQuery]=useState('');
 const visibleStores=useMemo(()=>searchStores(stores,query),[stores,query]);
 const [busy,setBusy]=useState(isWeb);
 const [error,setError]=useState('');
 const [logoutPending,setLogoutPending]=useState(false);
 const [restoreState,setRestoreState]=useState<'checking'|'unavailable'|'done'>(isWeb?'checking':'done');
 const [restoreAttempt,setRestoreAttempt]=useState(0);
 useEffect(()=>{
  if(!client){setBusy(false);return;}
  if(!isWeb){
   if(initial)void refresh();
   return;
  }
  let active=true;
  setRestoreState('checking');setBusy(true);setError('');
  setSession(null);setStores([]);setSelected(null);setQuery('');
  void restoreBrowserSession(client.list).then(result=>{
   if(!active)return;
   if(result.state==='authenticated'){
    setSession(result.session);setStores(result.stores);
    if(result.denied)setError('الحساب غير مخوّل لإدارة المتاجر.');
   }
   setRestoreState(result.state==='unavailable'?'unavailable':'done');
   setBusy(false);
  });
  return ()=>{active=false};
 },[client,isWeb,restoreAttempt]);
 function clearData(){setStores([]);setSelected(null)}
 function clearSession(){setPending(null);setDraftName('');remember(null);setSession(null);clearData();setQuery('');setLogoutPending(false)}
 function explain(e:unknown){
  if(e instanceof ServiceError){
   if(e.status===401){clearSession();return 'انتهت الجلسة أو بيانات الدخول غير صحيحة.';}
   if(e.status===403){clearData();setQuery('');return 'الحساب غير مخوّل لإدارة المتاجر.';}
   if(e.status===404){clearData();return 'المتجر غير متاح لهذا الحساب. حدّث القائمة.';}
   if(e.status===400)return 'تحقق من بيانات تسجيل الدخول ثم أعد المحاولة.';
  }
  return 'تعذر الاتصال بالخدمة. أعد المحاولة.';
 }
 async function signIn(){
  if(!client||busy)return;setBusy(true);setError('');clearData();setQuery('');
  try{const s=await client.login(identifier.trim(),password);if(s.mode==="native")remember(s);setSession(s);setStores(await client.list(s))}
  catch(e){setError(explain(e))}
  finally{setPassword('');setBusy(false)}
 }
 async function refresh(){
  if(!client||!session||busy||logoutPending)return;setBusy(true);setError('');clearData();
  try{setStores(await client.list(session))}catch(e){setError(explain(e))}finally{setBusy(false)}
 }
 async function detail(id:number){
  if(!client||!session||busy||logoutPending)return;setBusy(true);setError('');setSelected(null);
  try{setSelected(await client.detail(session,id))}catch(e){setError(explain(e))}finally{setBusy(false)}
 }
 async function createDraft(){
  if(!client||!session||busy||logoutPending)return;
  setBusy(true);setError('');clearData();setQuery('');
  try{
   const draft=pending??{name:draftName.trim(),requestId:globalThis.crypto.randomUUID()};
   setPending(draft);
   const saved=await client.createDraft(session,draft);
   setPending(null);setDraftName('');
   const current=await client.list(session);
   setStores(current);setSelected(current.find(store=>store.id===saved.id)??null);
  }catch(e){
   if(e instanceof ServiceError&&[400,401,403,409].includes(e.status)){
    setPending(null);
    setError(e.status===400?'تحقق من اسم المتجر.':e.status===409?'تعذر تكرار الطلب. حدّث القائمة للتحقق من المتاجر.':explain(e));
   }else setError('تعذر تأكيد النتيجة. حدّث القائمة قبل إنشاء مسودة أخرى.');
  }finally{setBusy(false)}
 }
 async function logout(){
  if(!client||!session||busy)return;setBusy(true);setError('');clearData();setQuery('');setLogoutPending(true);remember(null);
  try{await client.logout(session);clearSession()}
  catch{setError('تعذر تأكيد إبطال الجلسة. أعد محاولة تسجيل الخروج.')}
  finally{setBusy(false)}
 }
 return <ScrollView contentContainerStyle={{flexGrow:1}}>
 <YStack flex={1} p="4" gap="4" w="100%" maxW={560} self="center" bg="background">
  <H2 text="right">بثواني للأعمال</H2>
  <Paragraph text="right">إدارة المتاجر المصرح بها</Paragraph>
  {!client?<Paragraph text="right">عناوين الخدمات غير مضبوطة أو غير آمنة.</Paragraph>:
   restoreState==='checking'?<Paragraph text="right">جارٍ التحقق من الجلسة.</Paragraph>:
   restoreState==='unavailable'?<YStack gap="3">
    <Paragraph text="right" accessibilityRole="alert">تعذر التحقق من الجلسة. لم يتم تأكيد انتهاء تسجيل الدخول.</Paragraph>
    <Button disabled={busy} onPress={()=>{setBusy(true);setRestoreState('checking');setRestoreAttempt(n=>n+1)}}>إعادة التحقق من الجلسة</Button>
   </YStack>:
   !session?<YStack gap="3">
    <Paragraph text="right">تسجيل الدخول</Paragraph>
    <Input aria-label="البريد الإلكتروني" placeholder="البريد الإلكتروني" value={identifier} onChangeText={setIdentifier} autoCapitalize="none" keyboardType="email-address" disabled={busy}/>
    <Input aria-label="كلمة المرور" placeholder="كلمة المرور" value={password} onChangeText={setPassword} secureTextEntry type={isWeb?'password':undefined} disabled={busy}/>
    <Button disabled={busy||!identifier.trim()||!password} onPress={signIn}>دخول</Button>
   </YStack>:<YStack gap="3">
    {!logoutPending?<><Button disabled={busy} onPress={refresh}>تحديث المتاجر</Button>
    {typeof globalThis.crypto?.randomUUID==='function'?<YStack gap="2">
     <Paragraph text="right">مسودة متجر جديد غير منشور</Paragraph>
     <Input aria-label="اسم المتجر الجديد" value={draftName} onChangeText={setDraftName} maxLength={100} disabled={busy||!!pending} placeholder="اسم المتجر"/>
     <Button disabled={busy||!draftName.trim()} onPress={createDraft}>{pending?'إعادة تأكيد الطلب نفسه':'إنشاء مسودة'}</Button>
    </YStack>:<Paragraph text="right">إنشاء المسودات غير متاح على هذا الجهاز.</Paragraph>}
    {stores.length===0&&!busy&&!error?<Paragraph text="right">لا توجد متاجر مصرح بها.</Paragraph>:null}
    {stores.length>0?<YStack gap="2">
     <Input aria-label="البحث في المتاجر المصرح بها" placeholder="ابحث بالاسم أو المعرف" value={query} onChangeText={value=>{setQuery(value);setSelected(null)}} disabled={busy}/>
     {query?<Button disabled={busy} onPress={()=>{setQuery('');setSelected(null)}}>مسح البحث</Button>:null}
     <Paragraph text="right">عرض {visibleStores.length} من {stores.length} متجر</Paragraph>
     {visibleStores.length===0?<Paragraph text="right">لا توجد نتائج مطابقة للبحث.</Paragraph>:null}
    </YStack>:null}
    {visibleStores.map(store=><Button key={store.id} disabled={busy} onPress={()=>detail(store.id)}>{store.name}</Button>)}
    {selected?<YStack p="3" borderWidth={1} borderColor="border-color" gap="2"><H2 text="right">{selected.name}</H2><Paragraph text="right">معرف المتجر: {selected.id}</Paragraph></YStack>:null}</>:null}
    <Button disabled={busy} onPress={logout}>تسجيل الخروج</Button>
   </YStack>}
   {busy?<Spinner aria-label="جارٍ التحميل"/>:null}
   {error?<Paragraph accessibilityRole="alert" text="right">{error}</Paragraph>:null}
 </YStack>
 </ScrollView>
}
