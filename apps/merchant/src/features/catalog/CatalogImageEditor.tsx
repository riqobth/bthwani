import {useCallback,useEffect,useRef,useState} from 'react';
import {Platform} from 'react-native';
import {Image} from 'expo-image';
import {ServiceError} from '@bthwani/api-client';
import {Banner,Body,Button,Card,ItemTitle,Stack} from '@bthwani/ui-expo/components';
import {confirmationFeedback} from '@bthwani/ui-expo/feedback';
import {pickCatalogImage} from './pick-catalog-image';
import type {GTINAccess} from './GTINPanel';

export function CatalogImageEditor({access,itemId,onClose}:{access:GTINAccess;itemId:number;onClose:()=>void}){
 const [saved,setSaved]=useState<{digest:string;base64:string}>();
 const [draft,setDraft]=useState<string>();
 const [busy,setBusy]=useState(false);
 const [message,setMessage]=useState('');
 const alive=useRef(true);
 const {client,session,storeId}=access;
 useEffect(()=>{alive.current=true;return ()=>{alive.current=false}},[]);
 const load=useCallback(async()=>{
  setBusy(true);setMessage('');
  try{const image=await client.ownerCatalogImage(session,storeId,itemId);
   if(alive.current){setSaved(image);setDraft(undefined);}}
  catch{if(alive.current)setMessage('تعذّرت قراءة الصورة الحالية.');}
  finally{if(alive.current)setBusy(false)}
 },[client,session,storeId,itemId]);
 useEffect(()=>{void load()},[load]);
 async function pick(camera:boolean){
  if(busy)return;setBusy(true);setMessage('');
  try{const base64=await pickCatalogImage(camera);if(alive.current&&base64!==null)setDraft(base64);}
  catch{if(alive.current)setMessage('تعذّر اختيار الصورة. تحقق من الإذن وحجم الصورة.');}
  finally{if(alive.current)setBusy(false)}
 }
 async function save(remove=false){
  if(!saved||busy)return;
  const content=remove?'':draft;
  if(content===undefined)return;
  setBusy(true);setMessage('');
  try{const next=await client.setOwnerCatalogImage(session,storeId,itemId,saved.digest,content);
   if(alive.current){confirmationFeedback();setSaved(next);setDraft(undefined);setMessage(remove?'أزيلت الصورة.':'حُفظت صورة المنتج.');}}
  catch(e){if(alive.current){setSaved(undefined);setDraft(undefined);
   setMessage(e instanceof ServiceError&&e.status===409?'تغيرت الصورة. أعد القراءة.':'لم يتأكد الحفظ. أعد القراءة قبل المحاولة.');}}
  finally{if(alive.current)setBusy(false)}
 }
 const preview=draft??saved?.base64;
 return <Card gap="sm">
  <ItemTitle>صورة المنتج</ItemTitle>
  <Body color="muted">تظهر الصورة للعملاء عندما يكون العرض منشورًا ومتاحًا. تأكد من حقك في استخدامها.</Body>
  {preview?<Image accessibilityLabel="معاينة صورة المنتج" source={{uri:'data:image/jpeg;base64,'+preview}} contentFit="contain" cachePolicy="none" style={{width:'100%',height:180}}/>:null}
  {saved?<Stack gap="sm">
   <Button variant="secondary" disabled={busy||!access.active} onPress={()=>void pick(false)}>اختيار صورة</Button>
   {Platform.OS!=='web'?<Button variant="secondary" disabled={busy||!access.active} onPress={()=>void pick(true)}>التقاط صورة</Button>:null}
   {draft!==undefined?<>
    <Button disabled={busy||!access.active} onPress={()=>void save()}>حفظ صورة المنتج</Button>
    <Button variant="ghost" disabled={busy} onPress={()=>setDraft(undefined)}>إلغاء التغيير</Button>
   </>:saved.digest?<Button variant="ghost" disabled={busy||!access.active} onPress={()=>void save(true)}>إزالة الصورة</Button>:null}
  </Stack>:<Button disabled={busy} onPress={()=>void load()}>إعادة قراءة الصورة</Button>}
  {message?<Banner tone="info" role="status">{message}</Banner>:null}
  <Button variant="ghost" disabled={busy} onPress={onClose}>إغلاق</Button>
 </Card>;
}
