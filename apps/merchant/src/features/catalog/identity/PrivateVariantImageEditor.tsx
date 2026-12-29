import {useEffect,useRef,useState} from 'react';
import {Image} from 'expo-image';
import {ServiceError} from '@bthwani/api-client';
import {Banner,Body,Button,Field,Stack} from '@bthwani/ui/components';
import {readStoreMediaFile} from '../../stores/appearance/read-store-media-file';
import type {GTINAccess} from './GTINLookup';

export function PrivateVariantImageEditor({access,variantId,itemId,blocked,onPendingChange}:{access:GTINAccess;variantId?:number;itemId?:number;blocked:boolean;onPendingChange?:(pending:boolean)=>void}){
 const [image,setImage]=useState<{digest:string;base64:string}>();
 const [draft,setDraft]=useState<string>();
 const [confirmed,setConfirmed]=useState(false);
 const [rights,setRights]=useState('');
 const [pending,setPending]=useState<{expected:string;base64:string;rightsReference:string;rightsConfirmed:boolean}>();
 const [busy,setBusy]=useState(false);
 const [message,setMessage]=useState('');
 const [reload,setReload]=useState(0);
 const lock=useRef(false);
 useEffect(()=>{
  onPendingChange?.(!!pending);
  return ()=>onPendingChange?.(false);
 },[pending,onPendingChange]);
 useEffect(()=>{
  // Reload requests a fresh read even when the selected variant is unchanged.
  void reload;
  let live=true;
  const read=itemId!==undefined?access.client.storePrivateItemImage(access.session,access.storeId,itemId):
   variantId!==undefined?access.client.storePrivateVariantImage(access.session,access.storeId,variantId):null;
  void read?.then(value=>{if(live)setImage(value)},error=>{if(live){setImage(undefined);setMessage(error instanceof ServiceError&&error.status===404?
   'صورة هذا المنتج تُدار من لوحة المشغّل أو لم يعد العرض متاحًا.':'تعذر تحميل صورة المنتج. أعد التحميل.')}});
  return ()=>{live=false};
 },[access,variantId,itemId,reload]);
 async function choose(){
  if(lock.current||blocked||!access.active||pending)return;
  try{const next=await readStoreMediaFile('cover');if(next!==null){setDraft(next);setConfirmed(false);setMessage('')}}
  catch(error){setMessage(error instanceof Error?error.message:'تعذر قراءة الصورة.')}
 }
 async function save(remove=false){
  if(lock.current||blocked||!access.active||!image||(!pending&&!remove&&(!draft||!confirmed)))return;
  const input=pending??{expected:image.digest,base64:remove?'':(draft??''),rightsReference:remove?'':rights.trim(),rightsConfirmed:!remove&&confirmed};
  lock.current=true;setBusy(true);setPending(input);setMessage('');
  try{
   const next=itemId!==undefined?await access.client.setStorePrivateItemImage(access.session,access.storeId,itemId,input.expected,input.base64,input.rightsReference,input.rightsConfirmed):
    variantId!==undefined?await access.client.setStorePrivateVariantImage(access.session,access.storeId,variantId,input.expected,input.base64,input.rightsReference,input.rightsConfirmed):null;
   if(!next)return;
   setImage(next);setPending(undefined);setDraft(undefined);setConfirmed(false);setRights('');setMessage(input.base64?'حُفظت صورة المنتج.':'أزيلت صورة المنتج.');
  }catch(error){
   if(error instanceof ServiceError&&[400,403,404,409].includes(error.status)){
    setPending(undefined);setImage(undefined);setDraft(undefined);setConfirmed(false);
    setMessage('تعذر حفظ الصورة. أعد التحميل للتحقق من الصلاحية والنسخة الحالية.');
   }else setMessage('لم تتأكد نتيجة الحفظ. أعد تأكيد العملية نفسها أو أعد التحميل.');
  }finally{lock.current=false;setBusy(false)}
 }
 return <Stack gap="sm" testID="private-product-image-editor">
  <Body emphasis="strong">صورة المنتج الخاص بالمتجر</Body>
  {message?<Banner tone="info" role="status">{message}</Banner>:null}
  {draft||image?.base64?<Image source={{uri:'data:image/'+(draft?(draft.startsWith('iVBORw0KGgo')?'png':'jpeg'):'jpeg')+';base64,'+(draft||image?.base64)}}
   accessibilityLabel="معاينة صورة المنتج" contentFit="contain" style={{width:'100%',height:160}}/>:
   image?<Body color="muted">لم تُضف صورة لهذا المنتج.</Body>:null}
  {image&&!pending?<Button variant="secondary" disabled={blocked||busy} onPress={()=>void choose()}>اختيار صورة المنتج</Button>:null}
  {draft&&!pending?<Button variant="secondary" selected={confirmed} disabled={blocked||busy} onPress={()=>setConfirmed(v=>!v)}>
   {confirmed?'تم تأكيد حق الاستخدام':'أؤكد حق استخدام الصورة للمتجر'}</Button>:null}
  {draft&&!pending?<Field label="مرجع حق الاستخدام" maxLength={240} value={rights} onChangeText={setRights} disabled={blocked||busy}/>:null}
  {draft&&!pending?<Button disabled={blocked||busy||!confirmed||!rights.trim()||Array.from(rights).some(c=>c.charCodeAt(0)<32||c.charCodeAt(0)===127)} onPress={()=>void save()}>حفظ صورة المنتج</Button>:null}
  {image?.digest&&!draft&&!pending?<Button variant="danger" disabled={blocked||busy} onPress={()=>void save(true)}>إزالة الصورة</Button>:null}
  {pending?<Button disabled={blocked||busy} onPress={()=>void save()}>إعادة تأكيد العملية</Button>:null}
  <Button variant="ghost" disabled={busy} onPress={()=>{setPending(undefined);setDraft(undefined);setConfirmed(false);setRights('');setImage(undefined);setMessage('');setReload(n=>n+1)}}>إعادة تحميل الصورة</Button>
 </Stack>;
}
