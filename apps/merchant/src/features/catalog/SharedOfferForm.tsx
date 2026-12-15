import { parseIntegerInput } from '@bthwani/api-client';
import { useState,useRef } from 'react';
import { Button, Input, Paragraph, YStack } from 'tamagui';
import type { CatalogItem, CreateSharedOfferInput } from '@bthwani/api-client';

export function SharedOfferForm({item,pending,busy,onCreate,onClose}:{item:CatalogItem;pending:CreateSharedOfferInput|null;busy:boolean;onCreate:(id:number,input:CreateSharedOfferInput)=>Promise<'confirmed'|'rejected'|'unknown'>;onClose:()=>void}){
 const [price,setPrice]=useState(String(pending?.priceMinor??item.priceMinor));
 const [submitting,setSubmitting]=useState(false);
 const submittingRef=useRef(false);
 const amount=parseIntegerInput(price,1,Number.MAX_SAFE_INTEGER);
 const valid=amount!==null&&typeof globalThis.crypto?.randomUUID==='function';
 async function submit(){
  if(busy||submitting||submittingRef.current||(!pending&&!valid))return;
  const intent=pending??{requestId:globalThis.crypto.randomUUID(),sourceRevision:item.revision,priceMinor:amount!,currency:item.currency,available:false};
  submittingRef.current=true;setSubmitting(true);
  try{
   const outcome=await onCreate(item.id,intent);
   if(outcome==='confirmed')onClose();
  }finally{submittingRef.current=false;setSubmitting(false)}
 }
 return <YStack gap="2" p="3" borderWidth={1} borderColor="border-color" rounded="4">
  <Paragraph text="right">عرض إضافي للصنف نفسه — {item.title} · {item.unit}</Paragraph>
  <Paragraph text="right">يشترك في الرصيد الموجود ولا يضيف أي كمية. يبدأ العرض متوقفًا حتى تراجعه وتفعّله.</Paragraph>
  <Input aria-label="سعر العرض المشترك" text="right" direction="ltr" keyboardType="numeric" value={price} onChangeText={setPrice} disabled={busy||submitting||!!pending}/>
  <Paragraph text="right">{pending?.currency??item.currency}</Paragraph>
  {pending&&!submitting?<Paragraph text="right">لم تتأكد النتيجة بعد. أعد تأكيد الطلب نفسه دون إنشاء طلب جديد.</Paragraph>:null}
  <Button disabled={busy||submitting||(!pending&&!valid)} onPress={()=>void submit()}>{pending?'إعادة تأكيد العرض نفسه':'حفظ العرض المشترك'}</Button>
  <Button disabled={busy||submitting||!!pending} onPress={onClose}>إلغاء إنشاء العرض</Button>
 </YStack>
}
