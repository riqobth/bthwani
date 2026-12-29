import {ServiceError, type productClient, type Session, type StoreBusinessLinkInput, type StoreBusinessLinks} from '@bthwani/api-client';
import {Banner, Body, Button, Card, EmptyState, SectionTitle, Stack} from '@bthwani/ui/components';
import {useCallback, useEffect, useMemo, useRef, useState} from 'react';
import {Platform} from 'react-native';
import {createCommandSlot, nativeCommandEnvironment} from '../../../commands/command-slot';
import {nativeCommandStorage, webCommandStorage} from '../../../commands/command-storage';
import {merchantRequestId, supportsMerchantRequestId} from '../../../commands/request-id';

function validIntent(value: unknown): value is StoreBusinessLinkInput {
 if (!value || typeof value !== 'object') return false;
 const v = value as Partial<StoreBusinessLinkInput>;
 return typeof v.requestId === 'string' && /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(v.requestId) &&
  typeof v.expectedRevision === 'string' && /^(0|[1-9][0-9]*)$/.test(v.expectedRevision) &&
  (v.action === 'unlink' ? v.otherStoreId === undefined :
   v.action === 'link' && Number.isSafeInteger(v.otherStoreId) && (v.otherStoreId ?? 0) > 0);
}

export function StoreBusinessLinksPanel({client, session, storeId}: {
 client: ReturnType<typeof productClient>; session: Session; storeId: number;
}) {
 const scope = client.context(session);
 const slot = useMemo(() => {
  if (!scope || !/^[a-f0-9]{64}$/.test(scope)) return null;
  try {
   const native = Platform.OS !== 'web';
   return createCommandSlot<StoreBusinessLinkInput>({
    prefix:'bthwani.merchant.store-business.v1.', scope, entityKey:storeId,
    storage:native ? nativeCommandStorage : webCommandStorage,
    environment:native ? nativeCommandEnvironment(process.env.EXPO_PUBLIC_API_URL ?? '', process.env.EXPO_PUBLIC_IDENTITY_URL ?? '') : undefined,
    validate:validIntent, requestId:v=>v.requestId,
   });
  } catch {return null;}
 }, [scope, storeId]);
 const [data,setData] = useState<StoreBusinessLinks|null>(null);
 const [pending,setPending] = useState<StoreBusinessLinkInput|'unavailable'|null>(null);
 const [confirm,setConfirm] = useState<{action:'link'|'unlink'; id?:number; name?:string}|null>(null);
 const [notice,setNotice] = useState('');
 const [busy,setBusy] = useState(false);
 const working = useRef(false);
 const generation = useRef(0);
 const load=useCallback(async (after=0) => {
  const version=++generation.current;
  setBusy(true);
  try {
   const result=await client.storeBusinessLinks(session,storeId,after);
   if(version!==generation.current)return;
   setData(previous=>after && previous && previous.revision===result.revision ?
    {...result,candidates:[...previous.candidates,...result.candidates]} : result);
  } catch {
   if(version===generation.current){setData(null);setNotice('تعذر تحميل ارتباط المتاجر. أعد المحاولة.');}
  } finally {if(version===generation.current)setBusy(false);}
 },[client,session,storeId]);
 useEffect(()=>{
  setPending(slot ? slot.read() : 'unavailable');setConfirm(null);setNotice('');setData(null);
  void load();
  return ()=>{generation.current++;};
 },[slot,load]);
 async function submit(intent?:StoreBusinessLinkInput) {
  if(working.current||!slot||!data||pending==='unavailable')return;
  let command=typeof pending==='object'&&pending?pending:intent;
  if(!command){
   if(!confirm||!supportsMerchantRequestId())return;
   command={requestId:merchantRequestId(),action:confirm.action,expectedRevision:data.revision,
    ...(confirm.action==='link'&&confirm.id?{otherStoreId:confirm.id}:{})};
  }
  if(!pending&&!slot.write(command)){setNotice('تعذر حفظ محاولة التعديل. لم يتم الإرسال.');return;}
  working.current=true;setPending(command);setBusy(true);setNotice('');
  try{
   await client.changeStoreBusinessLink(session,storeId,command);
   slot.remove(command.requestId);setPending(slot.read());setConfirm(null);
   setNotice('تم تحديث ارتباط المتاجر.');await load();
  }catch(error){
   if(error instanceof ServiceError&&[400,409].includes(error.status)){
    slot.remove(command.requestId);setPending(slot.read());setConfirm(null);
    setNotice('تغيرت البيانات أو تعذر الربط. راجع الارتباطات الحالية.');await load();
   }else{
    setNotice('لم تتأكد نتيجة التعديل. تحقق من المحاولة نفسها قبل أي تعديل آخر.');
   }
  }finally{working.current=false;setBusy(false);}
 }
 return <Card padding="lg" gap="md">
  <Stack gap="xs">
   <SectionTitle>متاجر النشاط المرتبطة</SectionTitle>
   <Body color="muted">اربط المتاجر التي تتبع النشاط نفسه لإظهار اقتراح أقرب متجر للعملاء. يحتفظ كل متجر بعروضه وأسعاره وطلباته.</Body>
  </Stack>
  {notice?<Banner tone="info" role="status">{notice}</Banner>:null}
  {pending==='unavailable'?<Banner tone="warning" role="alert">تعذر فتح سجل محاولات التعديل لهذا الحساب.</Banner>:null}
  {pending&&pending!=='unavailable'?<Button disabled={busy} onPress={()=>void submit()}>التحقق من محاولة الربط المعلقة</Button>:null}
  {!data?<Button disabled={busy} onPress={()=>void load()}>تحميل ارتباط المتاجر</Button>:<>
   <Body>{data.linked?'المتجر مرتبط بنشاط مشترك.':'المتجر غير مرتبط بنشاط مشترك.'}</Body>
   {data.members.map(member=><Body key={member.id}>متجر مرتبط · {member.name}</Body>)}
   {data.linked?<Button disabled={busy||!!pending} onPress={()=>setConfirm({action:'unlink'})}>إلغاء ارتباط هذا المتجر</Button>:null}
   <SectionTitle>متاجر متاحة للربط</SectionTitle>
   {!data.published?<Body color="muted">انشر المتجر في السوق لإتاحة ربطه بمتاجر النشاط.</Body>:null}
   {data.published&&!data.candidates.length?<EmptyState title="لا توجد متاجر متاحة للربط."/>:null}
   {data.candidates.map(member=><Button key={member.id} variant="secondary" disabled={busy||!!pending}
    onPress={()=>setConfirm({action:'link',id:member.id,name:member.name})}>{`ربط ${member.name}`}</Button>)}
   {data.next?<Button disabled={busy||!!pending} onPress={()=>void load(data.next??0)}>عرض المزيد</Button>:null}
  </>}
  {confirm&&!pending?<Stack gap="sm">
   <Body>{confirm.action==='link'?`تأكيد أن ${confirm.name} يتبع النشاط نفسه؟ سيظهر الارتباط عند نشر المتجرين في السوق.`:'تأكيد إلغاء ارتباط هذا المتجر؟'}</Body>
   <Button variant="primary" disabled={busy} onPress={()=>void submit()}>تأكيد</Button>
   <Button variant="ghost" disabled={busy} onPress={()=>setConfirm(null)}>إلغاء</Button>
  </Stack>:null}
  {data?<Button variant="ghost" disabled={busy||!!pending} onPress={()=>{setConfirm(null);void load();}}>تحديث الارتباطات</Button>:null}
 </Card>;
}
