import {useEffect,useMemo,useRef,useState} from 'react';
import {Platform} from 'react-native';
import {ServiceError,validBundlePublicationCommand,isNonNilUuid,type BundlePublication,type BundlePublicationCommand} from '@bthwani/api-client';
import {Banner,Body,Button,Stack} from '@bthwani/ui-expo/components';
import {merchantRequestId,supportsMerchantRequestId} from '../request-id';
import {nativeStockTransferEnvironment} from '../inventory/stock-transfer-slot';
import {nativeStockTransferStorage,webStockTransferStorage} from '../inventory/stock-transfer-storage';
import type {GTINAccess} from './GTINLookup';

type Pending={recipeId:string;command:BundlePublicationCommand};
function valid(v:unknown):v is Pending{
 if(!v||typeof v!=='object'||Object.keys(v).length!==2)return false;
 const p=v as Pending;
 return isNonNilUuid(p.recipeId)&&validBundlePublicationCommand(p.command);
}
function publicationSlot(access:GTINAccess){
 const scope=access.client.context(access.session);
 if(!scope||!/^[a-f0-9]{64}$/.test(scope))return null;
 try{
  const env=Platform.OS==='web'?'':nativeStockTransferEnvironment(process.env.EXPO_PUBLIC_API_URL??'',process.env.EXPO_PUBLIC_IDENTITY_URL??'');
  const storage=Platform.OS==='web'?webStockTransferStorage:nativeStockTransferStorage;
  const key=`bthwani.merchant.bundle-publication.v1.${env?`native.${env}.`:''}${scope}.${access.storeId}`;
  const read=():Pending|'unavailable'|null=>{
   try{const raw=storage.read(key);if(!raw)return null;const p:unknown=JSON.parse(raw);return valid(p)?p:'unavailable'}catch{return 'unavailable'}
  };
  return {read,write:(p:Pending)=>{try{if(read()!==null||!valid(p))return false;storage.write(key,JSON.stringify(p));return true}catch{return false}},
   remove:(id:string)=>{const p=read();if(p&&p!=='unavailable'&&p.command.requestId===id){try{storage.clear(key)}catch{}}}};
 }catch{return null}
}
export function BundlePublicationControl({access,recipeId,onSelect}:{access:GTINAccess;recipeId:string|null;onSelect:(id:string|null)=>void}){
 const slot=useMemo(()=>publicationSlot(access),[access]);
 const [pending,setPending]=useState<Pending|'unavailable'|null>(()=>slot?.read()??null);
 const [status,setStatus]=useState<BundlePublication|null>(null);
 const [message,setMessage]=useState('');
 const [busy,setBusy]=useState(false);
 const generation=useRef(0),lock=useRef(false);
 async function load(id:string){
  const token=++generation.current;
  setStatus(null);setMessage('');
  try{const value=await access.client.bundlePublication(access.session,access.storeId,id);if(token===generation.current)setStatus(value)}
  catch{if(token===generation.current)setMessage('تعذّر تحميل حالة النشر. أعد المحاولة.')}
 }
 // The selected recipe owns this read. Ignore responses after navigation.
 // biome-ignore lint/correctness/useExhaustiveDependencies: load uses the current access scope.
 useEffect(()=>{if(recipeId)void load(recipeId);return ()=>{generation.current++}},[recipeId,access]);
 async function submit(){
  if(lock.current||!slot||pending==='unavailable'||!recipeId||!access.active)return;
  let p=pending;
  if(p&&p.recipeId!==recipeId)return;
  if(!p){
   if(!status||status.recipeId!==recipeId||!supportsMerchantRequestId())return;
   p={recipeId,command:{requestId:merchantRequestId(),expectedRevision:status.revision,published:!status.published}};
   if(!slot.write(p)){setMessage('تعذّر حفظ محاولة آمنة. لم يُرسل الطلب.');return}
   setPending(p);
  }
  lock.current=true;setBusy(true);setMessage('');
  try{
   await access.client.setBundlePublication(access.session,access.storeId,p.recipeId,p.command);
   slot.remove(p.command.requestId);setPending(null);
   await load(p.recipeId);setMessage('تم تأكيد تغيير النشر.');
  }catch(e){
   if(e instanceof ServiceError&&[400,409].includes(e.status)){
    slot.remove(p.command.requestId);setPending(null);await load(p.recipeId);setMessage('تغيّرت حالة المسودة أو تعذّر نشر مكوناتها. راجع الحالة الحالية.');
   }else setMessage('لم تتأكد النتيجة. أعد تأكيد تغيير النشر نفسه.');
  }finally{lock.current=false;setBusy(false)}
 }
 return <Stack gap="sm">
  {pending==='unavailable'?<Banner tone="warning">تعذّر قراءة محاولة النشر السابقة.</Banner>:null}
  {pending&&pending!=='unavailable'&&pending.recipeId!==recipeId?<Button variant="secondary" disabled={busy} onPress={()=>onSelect(pending.recipeId)}>استعادة محاولة النشر</Button>:null}
  {recipeId?<Stack gap="xs">
   {status?<Body role="status">{status.published?'المسودة منشورة':'المسودة غير منشورة'}</Body>:null}
   {pending&&pending!=='unavailable'&&pending.recipeId===recipeId?
    <Button disabled={busy} onPress={()=>void submit()}>إعادة تأكيد تغيير النشر</Button>:
    <Button disabled={busy||!!pending||!slot||!status||status.recipeId!==recipeId||!supportsMerchantRequestId()} onPress={()=>void submit()}>{status?.published?'سحب نشر الحزمة':'نشر الحزمة'}</Button>}
   <Button variant="ghost" disabled={busy} onPress={()=>void load(recipeId)}>تحديث حالة النشر</Button>
   <Button variant="ghost" disabled={busy} onPress={()=>onSelect(null)}>إغلاق إدارة النشر</Button>
  </Stack>:null}
  {message?<Banner tone="info" role="status">{message}</Banner>:null}
 </Stack>;
}
