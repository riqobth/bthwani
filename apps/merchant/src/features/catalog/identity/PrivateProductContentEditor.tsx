import {useState,useRef} from 'react';
import {Banner,Button,Stack} from '@bthwani/ui/components';
import {emptyProductContent,validProductContent,ServiceError,type CatalogueVariant} from '@bthwani/api-client';
import {ProductContentFields} from './ProductContentFields';
import type {GTINAccess} from './GTINLookup';

export function PrivateProductContentEditor({access,row,blocked,onSaved}:{access:GTINAccess;row:CatalogueVariant;blocked:boolean;
 onSaved:(revision:string,content:NonNullable<CatalogueVariant['content']>)=>void}){
 const [content,setContent]=useState(row.content??emptyProductContent);
 const [open,setOpen]=useState(false),[busy,setBusy]=useState(false),[message,setMessage]=useState('');
 const lock=useRef(false);
 async function save(){
  if(lock.current||blocked||!access.active)return;
  const value={nameEn:content.nameEn.trim(),descriptionAr:content.descriptionAr.trim(),descriptionEn:content.descriptionEn.trim()};
  if(!validProductContent(value)){setMessage('تحقق من النصوص وأطوالها.');return}
  lock.current=true;setBusy(true);setMessage('');
  try{
   const revision=await access.client.updateProductContent(access.session,row.productId,access.storeId,row.revision,value);
   onSaved(revision,value);setContent(value);setOpen(false);setMessage('حُفظت بيانات المنتج.');
  }catch(e){setMessage(e instanceof ServiceError&&e.status===409?'تغير المنتج. ابحث عنه مجددًا قبل الحفظ.':'تعذر تأكيد الحفظ. أعد المحاولة بالبيانات نفسها أو ابحث عن المنتج مجددًا.')}
  finally{lock.current=false;setBusy(false)}
 }
 return <Stack testID="private-product-content-editor" gap="sm">
  <Button variant="secondary" disabled={blocked||busy} onPress={()=>setOpen(v=>!v)}>{open?'إغلاق بيانات المنتج':'الأسماء والأوصاف'}</Button>
  {open?<><ProductContentFields value={content} onChange={setContent} disabled={blocked||busy}/>
   <Button disabled={blocked||busy} onPress={()=>void save()}>حفظ بيانات المنتج</Button></>:null}
  {message?<Banner tone="info">{message}</Banner>:null}
 </Stack>;
}
