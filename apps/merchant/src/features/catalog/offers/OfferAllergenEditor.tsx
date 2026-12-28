import {useEffect,useMemo,useRef,useState} from 'react';
import {Platform} from 'react-native';
import {
 ServiceError,validSaveOfferAllergensInput,validAllergenDeclaration,
 type OfferAllergenState,type SaveOfferAllergensInput,type AllergenDeclaration,
} from '@bthwani/api-client';
import {Banner,Body,Button,Field,Stack} from '@bthwani/ui/components';
import {createCommandSlot,nativeCommandEnvironment} from '../../../commands/command-slot';
import {nativeCommandStorage,webCommandStorage} from '../../../commands/command-storage';
import {merchantRequestId,supportsMerchantRequestId} from '../../../commands/request-id';
import type {GTINAccess} from '../identity/GTINLookup';

function allergenSlot(access:GTINAccess,item:number){
 const scope=access.client.context(access.session);
 if(!scope||!/^[a-f0-9]{64}$/.test(scope))return null;
 try{
  return createCommandSlot<SaveOfferAllergensInput>({
   prefix:'bthwani.merchant.offer-allergens.v1.',scope,entityKey:`${access.storeId}.${item}`,
   storage:Platform.OS==='web'?webCommandStorage:nativeCommandStorage,
   environment:Platform.OS==='web'?undefined:nativeCommandEnvironment(process.env.EXPO_PUBLIC_API_URL??'',process.env.EXPO_PUBLIC_IDENTITY_URL??''),
   validate:validSaveOfferAllergensInput,requestId:p=>p.requestId,
  });
 }catch{return null}
}
function lines(value:string){return value.split('\n').map(s=>s.trim()).filter(Boolean)}
function draftDeclaration(contains:string,mayContain:string):AllergenDeclaration{
 return {contains:lines(contains),mayContain:lines(mayContain)};
}

export function OfferAllergenEditor({access,item,displayTitle,blocked}:{access:GTINAccess;item:number;displayTitle:string;blocked:boolean}){
 const scope=access.client.context(access.session);
 const slot=useMemo(()=>allergenSlot(access,item),[access,item]);
 const [pending,setPending]=useState<SaveOfferAllergensInput|'unavailable'|null>(()=>slot?.read()??null);
 const [open,setOpen]=useState(false);
 const [state,setState]=useState<OfferAllergenState>();
 const [contains,setContains]=useState('');
 const [mayContain,setMayContain]=useState('');
 const [message,setMessage]=useState('');
 const [busy,setBusy]=useState(false);
 const generation=useRef(0),lock=useRef(false);
 async function load(){
  const token=++generation.current;
  setState(undefined);
  try{
   const next=await access.client.ownerOfferAllergens(access.session,access.storeId,item);
   if(token!==generation.current)return;
   setState(next);
   setContains(next.declaration?.contains.join('\n')??'');
   setMayContain(next.declaration?.mayContain.join('\n')??'');
   return true;
  }catch{
   if(token===generation.current){
    setContains('');setMayContain('');
    setMessage('تعذر تحميل تصريح الحساسية. أعد المحاولة.');
   }
  }
  return false;
 }
 // The access scope and item own the request lifecycle.
 // biome-ignore lint/correctness/useExhaustiveDependencies: opening starts a fresh read.
 useEffect(()=>{
  if(open&&access.active){setMessage('');void load()}
  return ()=>{generation.current++};
 },[open,scope,access.active,item]);
 const declaration=draftDeclaration(contains,mayContain);
 const valid=validAllergenDeclaration(declaration);
 const locked=blocked||busy||!!pending||!state||!access.active;
 async function submit(clear=false){
  if(lock.current||blocked||!access.active||!slot||pending==='unavailable')return;
  let command=pending;
  if(!command){
   if(!state||(!clear&&!valid)||!supportsMerchantRequestId())return;
   command={requestId:merchantRequestId(),expectedRevision:state.revision,identityVersion:state.identityVersion,
    declaration:clear?null:declaration};
   if(!slot.write(command)){setMessage('تعذر حفظ محاولة آمنة. لم يُرسل الطلب.');return}
   setPending(command);
  }
  lock.current=true;setBusy(true);setMessage('');
  try{
   await access.client.saveOfferAllergens(access.session,access.storeId,item,command);
   slot.remove(command.requestId);setPending(null);
   const loaded=await load();
   if(loaded)setMessage('تم تأكيد حفظ التصريح. عُرضت الحالة الحالية.');
  }catch(error){
   if(error instanceof ServiceError&&[400,409].includes(error.status)){
    slot.remove(command.requestId);setPending(null);await load();
    setMessage('تغير العرض أو التصريح. راجع البيانات الحالية قبل الحفظ.');
   }else setMessage('لم تتأكد نتيجة الحفظ. أعد تأكيد المحاولة نفسها.');
  }finally{lock.current=false;setBusy(false)}
 }
 if(!access.active)return null;
 return <Stack gap="sm" testID={`offer-allergens-${item}`}>
  <Button variant="secondary" expanded={open} disabled={busy} onPress={()=>setOpen(v=>!v)}>مسببات الحساسية</Button>
  {open?<Stack gap="sm">
   <Body>صرّح بالمسببات المعروفة لهذا العرض. افصل الأسماء بأسطر مستقلة.</Body>
   {state?<Stack gap="xs">
    <Body emphasis="strong">هوية العرض الحالية</Body>
    <Body>{state.identity.title} · {state.identity.label} · {state.identity.unit}</Body>
    <Body color="muted">معرف المنتج {state.identity.productId} · معرف الخيار {state.identity.variantId}</Body>
    {displayTitle!==`${state.identity.title} · ${state.identity.label}`?
     <Banner tone="warning" role="alert">تغيرت هوية العرض منذ تحميل القائمة. راجع الهوية الحالية أعلاه قبل الحفظ.</Banner>:null}
   </Stack>:null}
   {state?.stale?<Banner tone="warning" role="alert">تغيرت هوية العرض. راجع التصريح السابق وأكده بعد التحقق.</Banner>:null}
   {pending==='unavailable'||!slot?<Banner tone="warning" role="alert">تعذر الوصول إلى محاولة الحفظ المحفوظة.</Banner>:null}
   {pending&&pending!=='unavailable'?<>
    <Banner tone="warning" role="alert">توجد محاولة لم تتأكد نتيجتها.</Banner>
    <Button disabled={busy||blocked} onPress={()=>void submit()}>إعادة تأكيد التصريح نفسه</Button>
   </>:null}
   <Field label="يحتوي على" multiline numberOfLines={3} maxLength={1620} value={contains} disabled={locked} onChangeText={setContains}/>
   <Field label="قد يحتوي على" multiline numberOfLines={3} maxLength={1620} value={mayContain} disabled={locked} onChangeText={setMayContain}/>
   {!valid?<Body color="muted">أدخل من اسم واحد إلى 20 اسمًا دون تكرار، وبحد أقصى 80 حرفًا لكل اسم.</Body>:null}
   <Button variant="primary" disabled={locked||!valid||!slot||!supportsMerchantRequestId()} onPress={()=>void submit()}>حفظ تصريح الحساسية</Button>
   <Button variant="secondary" disabled={locked||!state?.declaration||!slot||!supportsMerchantRequestId()} onPress={()=>void submit(true)}>إزالة التصريح وإظهار المعلومات غير معروفة</Button>
   <Button variant="ghost" disabled={busy||!!pending} onPress={()=>{setMessage('');void load()}}>تحميل التصريح الحالي</Button>
   {message?<Banner tone="info" role="status">{message}</Banner>:null}
  </Stack>:null}
 </Stack>;
}
