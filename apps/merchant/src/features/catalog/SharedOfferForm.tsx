import { merchantRequestId, supportsMerchantRequestId } from '../request-id';
import { parseIntegerInput } from '@bthwani/api-client';
import { useState,useRef } from 'react';
import { Button, Field, Body, Stack } from '@bthwani/ui-expo/components';
import type { CatalogItem, CreateSharedOfferInput } from '@bthwani/api-client';

export function SharedOfferForm({item,pending,busy,onCreate,onClose}:{item:CatalogItem;pending:CreateSharedOfferInput|null;busy:boolean;onCreate:(id:number,input:CreateSharedOfferInput)=>Promise<'confirmed'|'rejected'|'unknown'>;onClose:()=>void}){
 const [price,setPrice]=useState(String(pending?.priceMinor??item.priceMinor));
 const [submitting,setSubmitting]=useState(false);
 const submittingRef=useRef(false);
 const amount=parseIntegerInput(price,0,Number.MAX_SAFE_INTEGER);
 const valid=amount!==null&&supportsMerchantRequestId();
 async function submit(){
  if(busy||submitting||submittingRef.current||(!pending&&!valid))return;
  const intent=pending??{requestId:merchantRequestId(),sourceRevision:item.revision,priceMinor:amount!,currency:item.currency,available:false};
  submittingRef.current=true;setSubmitting(true);
  try{
   const outcome=await onCreate(item.id,intent);
   if(outcome==='confirmed')onClose();
  }finally{submittingRef.current=false;setSubmitting(false)}
 }
 return <Stack gap="sm" padding="md" borderWidth={1} borderColor="border" radius="medium">
  <Body align="right">عرض إضافي للصنف نفسه — {item.title} · {item.unit}</Body>
  <Body align="right">يشترك في الرصيد الموجود ولا يضيف أي كمية. يبدأ العرض متوقفًا حتى تراجعه وتفعّله.</Body>
  <Field aria-label="سعر العرض المشترك" align="right" direction="ltr" keyboardType="numeric" value={price} onChangeText={setPrice} disabled={busy||submitting||!!pending}/>
  <Body align="right">{pending?.currency??item.currency}</Body>
  {pending&&!submitting?<Body align="right">لم تتأكد النتيجة بعد. أعد تأكيد الطلب نفسه دون إنشاء طلب جديد.</Body>:null}
  <Button disabled={busy||submitting||(!pending&&!valid)} onPress={()=>void submit()}>{pending?'إعادة تأكيد العرض نفسه':'حفظ العرض المشترك'}</Button>
  <Button disabled={busy||submitting||!!pending} onPress={onClose}>إلغاء إنشاء العرض</Button>
 </Stack>
}
