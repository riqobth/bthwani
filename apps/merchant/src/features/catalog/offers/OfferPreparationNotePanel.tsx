import {useEffect,useMemo,useRef,useState} from 'react';
import {Platform} from 'react-native';
import {ServiceError,validSaveOfferPreparationNoteInput,type OfferPreparationNote,type SaveOfferPreparationNoteInput} from '@bthwani/api-client';
import {Banner,Body,Button,Stack} from '@bthwani/ui/components';
import {createCommandSlot,nativeCommandEnvironment} from '../../../commands/command-slot';
import {nativeCommandStorage,webCommandStorage} from '../../../commands/command-storage';
import {merchantRequestId,supportsMerchantRequestId} from '../../../commands/request-id';
import type {GTINAccess} from '../identity/GTINLookup';

function noteSlot(access:GTINAccess,item:number){
 const scope=access.client.context(access.session);
 if(!scope||!/^[a-f0-9]{64}$/.test(scope))return null;
 try{
  return createCommandSlot<SaveOfferPreparationNoteInput>({
   prefix:'bthwani.merchant.preparation-note.v1.',scope,entityKey:`${access.storeId}.${item}`,
   storage:Platform.OS==='web'?webCommandStorage:nativeCommandStorage,
   environment:Platform.OS==='web'?undefined:nativeCommandEnvironment(process.env.EXPO_PUBLIC_API_URL??'',process.env.EXPO_PUBLIC_IDENTITY_URL??''),
   validate:validSaveOfferPreparationNoteInput,requestId:p=>p.requestId,
  });
 }catch{return null}
}

export function OfferPreparationNotePanel(props:{access:GTINAccess;item:number;blocked:boolean}){
 const {access,item}=props;
 return <PreparationNoteEditor key={`${access.client.context(access.session)}:${access.storeId}:${item}`} {...props}/>;
}
function PreparationNoteEditor({access,item,blocked}:{access:GTINAccess;item:number;blocked:boolean}){
 const scope=access.client.context(access.session);
 // The account and Store own the command slot.
 // biome-ignore lint/correctness/useExhaustiveDependencies: the keyed editor owns the scoped slot.
 const slot=useMemo(()=>noteSlot(access,item),[scope,access.storeId,item]);
 const [pending,setPending]=useState<SaveOfferPreparationNoteInput|'unavailable'|null>(()=>slot?.read()??null);
 const [open,setOpen]=useState(false);
 const [state,setState]=useState<OfferPreparationNote>();
 const [enabled,setEnabled]=useState<boolean>();
 const [message,setMessage]=useState('');
 const [busy,setBusy]=useState(false);
 const generation=useRef(0),running=useRef(false);
 async function load(){
  const token=++generation.current;
  setState(undefined);setEnabled(undefined);
  try{
   const value=await access.client.ownerOfferPreparationNote(access.session,access.storeId,item);
   if(token!==generation.current)return false;
   setState(value);setEnabled(value.enabled);return true;
  }catch{
   if(token===generation.current)setMessage('تعذّر تحميل إعداد ملاحظة التحضير. أعد المحاولة.');
   return false;
  }
 }
 // biome-ignore lint/correctness/useExhaustiveDependencies: opening starts a fresh scoped read.
 useEffect(()=>{
  if(open&&access.active){setMessage('');void load()}
  return ()=>{generation.current++};
 },[open,scope,access.active,item]);
 async function save(){
  if(running.current||blocked||!access.active||!slot||pending==='unavailable')return;
  let command=pending;
  if(!command){
   if(!state||enabled===undefined||(!state.stale&&enabled===state.enabled)||!supportsMerchantRequestId())return;
   command={requestId:merchantRequestId(),expectedRevision:state.revision,identityVersion:state.identityVersion,enabled};
   if(!slot.write(command)){setMessage('تعذّر حفظ محاولة آمنة. لم يُرسل الطلب.');return}
   setPending(command);
  }
  running.current=true;setBusy(true);setMessage('');
  try{
   await access.client.saveOfferPreparationNote(access.session,access.storeId,item,command);
   slot.remove(command.requestId);setPending(null);
   if(await load())setMessage('تم تأكيد الإعداد وعرض الحالة الحالية.');
  }catch(error){
   if(error instanceof ServiceError&&[400,404,409].includes(error.status)){
    slot.remove(command.requestId);setPending(null);await load();
    setMessage('تغيّر العرض أو الإعداد. راجع الحالة الحالية قبل الحفظ.');
   }else setMessage('لم تتأكد نتيجة الحفظ. أعد تأكيد المحاولة نفسها.');
  }finally{running.current=false;setBusy(false)}
 }
 if(!access.active)return null;
 const locked=blocked||busy||!!pending||!state;
 return <Stack gap="sm" testID={`offer-preparation-note-${item}`}>
  <Button variant="secondary" expanded={open} disabled={busy} onPress={()=>setOpen(v=>!v)}>ملاحظة تحضير الصنف</Button>
  {open?<Stack gap="sm">
   <Body>أكّد أن هذا العرض صنف غذائي للسماح للعميل بملاحظة تحضير اختيارية. لا تغيّر الملاحظة السعر.</Body>
   {state?.stale?<Banner tone="warning" role="alert">تغيّرت هوية العرض. راجع الإعداد وأكّده مجددًا.</Banner>:null}
   {state?<Stack gap="xs">
    <Body emphasis="strong">{state.identity.title} · {state.identity.label} · {state.identity.unit}</Body>
    <Body color="muted">معرف المنتج {state.identity.productId} · معرف الخيار {state.identity.variantId}</Body>
    <Body color="muted">الإعداد الحالي · {state.enabled&&!state.stale?'مسموح':'غير مفعّل'}</Body>
    <Button variant={enabled?'primary':'secondary'} selected={enabled===true} disabled={locked} onPress={()=>{setEnabled(true);setMessage('')}}>أؤكد أنه صنف غذائي وأسمح بالملاحظة</Button>
    <Button variant={enabled===false?'primary':'secondary'} selected={enabled===false} disabled={locked} onPress={()=>{setEnabled(false);setMessage('')}}>إيقاف الملاحظة</Button>
    <Button disabled={locked||enabled===undefined||(!state.stale&&enabled===state.enabled)||!supportsMerchantRequestId()} onPress={()=>void save()}>حفظ الإعداد</Button>
   </Stack>:null}
   {pending==='unavailable'||!slot?<Banner tone="warning" role="alert">تعذّر الوصول إلى محاولة الحفظ المحفوظة.</Banner>:null}
   {pending&&pending!=='unavailable'?<>
    <Banner tone="warning" role="alert">توجد محاولة لم تتأكد نتيجتها.</Banner>
    <Button disabled={blocked||busy} onPress={()=>void save()}>إعادة تأكيد الإعداد نفسه</Button>
   </>:null}
   {!pending?<Button variant="ghost" disabled={blocked||busy} onPress={()=>{setMessage('');void load()}}>تحديث الإعداد الحالي</Button>:null}
   {message?<Banner tone="info" role="status">{message}</Banner>:null}
  </Stack>:null}
 </Stack>;
}
