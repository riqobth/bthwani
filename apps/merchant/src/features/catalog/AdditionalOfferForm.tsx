import { merchantRequestId, supportsMerchantRequestId } from '../request-id';
import { formatMoney,parseIntegerInput } from '@bthwani/api-client';
import { useState,useRef } from 'react';
import { Banner, Button, Card, Field, Body } from '@bthwani/ui-expo/components';
import type { CatalogItem, CreateSharedOfferInput } from '@bthwani/api-client';

export function AdditionalOfferForm({item,pending,busy,onCreate,onClose}:{item:CatalogItem;pending:CreateSharedOfferInput|null;busy:boolean;onCreate:(id:number,input:CreateSharedOfferInput)=>Promise<'confirmed'|'rejected'|'unknown'>;onClose:()=>void}){
 const [price,setPrice]=useState(String(pending?.priceMinor??item.priceMinor));
 const [submitting,setSubmitting]=useState(false);
 const submittingRef=useRef(false);
 const amount=parseIntegerInput(price,0,Number.MAX_SAFE_INTEGER);
 const valid=amount!==null&&supportsMerchantRequestId();
 async function submit(){
  if(busy||submitting||submittingRef.current||(!pending&&(!valid||amount===null)))return;
  const intent=pending??(amount!==null?{requestId:merchantRequestId(),sourceRevision:item.revision,priceMinor:amount,currency:item.currency,available:false}:null);
  if(!intent)return;
  submittingRef.current=true;setSubmitting(true);
  try{
   const outcome=await onCreate(item.id,intent);
   if(outcome==='confirmed')onClose();
  }finally{submittingRef.current=false;setSubmitting(false)}
 }
 return <Card gap="sm">
  <Body emphasis="strong">عرض إضافي للصنف نفسه — {item.title} · {item.unit}</Body>
  <Body color="muted">يشترك في الرصيد الموجود ولا يضيف أي كمية. يبدأ العرض متوقفًا حتى تراجعه وتفعّله.</Body>
  <Field aria-label="سعر العرض الإضافي" keyboardType="numeric" value={price} onChangeText={setPrice} disabled={busy||submitting||!!pending}/>
  <Body>{amount!==null?formatMoney(amount,pending?.currency??item.currency):pending?.currency??item.currency}</Body>
  {pending&&!submitting?<Banner tone="warning">لم تتأكد النتيجة بعد. أعد تأكيد الطلب نفسه دون إنشاء طلب جديد.</Banner>:null}
  <Button disabled={busy||submitting||(!pending&&!valid)} onPress={()=>void submit()}>{pending?'إعادة تأكيد العرض نفسه':'حفظ العرض الإضافي'}</Button>
  <Button disabled={busy||submitting||!!pending} onPress={onClose}>إلغاء إنشاء العرض</Button>
 </Card>
}
