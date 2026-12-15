import { useRef, useState } from 'react';
import { Button, H4, Input, Paragraph, YStack } from 'tamagui';
import { parseIntegerInput, type CatalogItem, type UpdateCatalogItemInput } from '@bthwani/api-client';

export type OfferUpdateOutcome='confirmed'|'conflict'|'rejected'|'unknown';

type Props={
 item:CatalogItem;
 busy:boolean;
 onSave:(itemId:number,input:UpdateCatalogItemInput)=>Promise<OfferUpdateOutcome>;
 onClose:()=>void;
};

function fields(item:CatalogItem){
 return {title:item.title,unit:item.unit,price:String(item.priceMinor),currency:item.currency,stock:String(item.stockQty),available:item.available};
}

export function OfferEditForm({item,busy,onSave,onClose}:Props){
 const [base,setBase]=useState(item);
 const [draft,setDraft]=useState(()=>fields(item));
 const [attempt,setAttempt]=useState<UpdateCatalogItemInput|null>(null);
 const [outcome,setOutcome]=useState<OfferUpdateOutcome|null>(null);
 const [submitting,setSubmitting]=useState(false);
 const inFlight=useRef(false);
 const stale=item.revision!==base.revision;
 const price=parseIntegerInput(draft.price,0,Number.MAX_SAFE_INTEGER);
 const stock=parseIntegerInput(draft.stock,0,2147483647);
 const title=draft.title.trim(),unit=draft.unit.trim(),currency=draft.currency.trim();
 const valid=title.length>0&&[...title].length<=120&&unit.length>0&&[...unit].length<=40&&/^[A-Z]{3}$/.test(currency)&&price!==null&&stock!==null;
 const changed=title!==base.title||unit!==base.unit||price!==base.priceMinor||currency!==base.currency||stock!==base.stockQty||draft.available!==base.available;
 const locked=busy||submitting||!!attempt||stale;
 const canSave=!busy&&!submitting&&(!!attempt||(!stale&&valid&&changed));
 function change<K extends keyof typeof draft>(key:K,value:(typeof draft)[K]){
  setDraft(prev=>({...prev,[key]:value,...(key==='unit'&&value!==prev.unit?{stock:''}:{})}));
  setOutcome(null);
 }
 function reload(){
  setBase(item);setDraft(fields(item));setOutcome(null);setAttempt(null);
 }
 async function save(){
  if(!canSave||inFlight.current)return;
  if(!attempt&&(!valid||stale||price===null||stock===null))return;
  const body=attempt??{title,unit,priceMinor:price!,currency,stockQty:stock!,available:draft.available,revision:base.revision};
  inFlight.current=true;setSubmitting(true);setOutcome(null);setAttempt(body);
  try{
   const result=await onSave(item.id,body);
   if(result==='confirmed'){onClose();return}
   setOutcome(result);
   if(result!=='unknown')setAttempt(null);
  }finally{inFlight.current=false;setSubmitting(false)}
 }
 return <YStack gap="3" p="3" borderTopWidth={1} borderColor="border-color">
  <H4 text="right">تحرير العرض</H4>
  <Paragraph text="right">النسخة {base.revision} • اسم المنتج والرصيد مشتركان بين عروض الصنف نفسه. السعر والتوفر لهذا العرض.</Paragraph>
  <YStack gap="1">
   <Paragraph text="right" fontWeight="700">بيانات المنتج</Paragraph>
   <Paragraph text="right">اسم المنتج</Paragraph>
   <Input aria-label="اسم المنتج المعدّل" text="right" value={draft.title} maxLength={120} disabled={locked} onChangeText={v=>change('title',v)}/>
  </YStack>
  <YStack gap="1">
   <Paragraph text="right" fontWeight="700">السعر والتوفر</Paragraph>
   <Paragraph text="right">السعر بالوحدة الصغرى</Paragraph>
   <Input aria-label="سعر العرض المعدّل" text="right" direction="ltr" keyboardType="numeric" value={draft.price} disabled={locked} onChangeText={v=>change('price',v)}/>
   <Paragraph text="right">العملة</Paragraph>
   <Input aria-label="عملة العرض المعدّل" text="right" direction="ltr" autoCapitalize="characters" maxLength={3} value={draft.currency} disabled={locked} onChangeText={v=>change('currency',v)}/>
   <Button disabled={locked} onPress={()=>change('available',!draft.available)}>{draft.available?'العرض متاح — إيقاف':'العرض متوقف — تفعيل'}</Button>
  </YStack>
  <YStack gap="1">
   <Paragraph text="right" fontWeight="700">المخزون</Paragraph>
   <Paragraph text="right">الوحدة</Paragraph>
   <Input aria-label="وحدة العرض المعدّلة" text="right" value={draft.unit} maxLength={40} disabled={locked} onChangeText={v=>change('unit',v)}/>
   {unit!==base.unit?<Paragraph text="right">تغيير الوحدة يتطلب إدخال رصيد جديد صريح؛ لا نحول الكمية السابقة تلقائيًا. قد تمنع العروض المشتركة أو الحجوزات هذا التغيير.</Paragraph>:null}
   <Paragraph text="right">الرصيد المتاح بعد التعديل</Paragraph>
   <Input aria-label="كمية العرض المعدّلة" text="right" direction="ltr" keyboardType="numeric" value={draft.stock} disabled={locked} onChangeText={v=>change('stock',v)}/>
   <Paragraph text="right">إدخال كمية جديدة يؤثر في الرصيد المشترك، ولا يغيّر حجوزات الطلبات السابقة.</Paragraph>
  </YStack>
  {attempt&&outcome==='unknown'?<Paragraph role="alert" text="right">لم تتأكد نتيجة الحفظ. أعد تأكيد التعديل نفسه دون تغيير بياناته.</Paragraph>:null}
  {stale&&!attempt?<YStack gap="1">
   <Paragraph role="alert" text="right">تغيّرت النسخة المعروضة. راجع البيانات الحالية قبل تعديلها مجددًا.</Paragraph>
   <Button disabled={busy||submitting} onPress={reload}>تحميل النسخة الحالية</Button>
  </YStack>:null}
  {outcome==='conflict'&&!stale?<Paragraph role="alert" text="right">لم يُقبل التعديل. راجع الوحدة والحجوزات والعروض المشتركة أو حدّث المتجر.</Paragraph>:null}
  {!valid&&!attempt?<Paragraph text="right">أدخل اسمًا ووحدة وعملة صحيحة وسعرًا وكمية صحيحين دون كسور.</Paragraph>:null}
  <Button theme="accent" disabled={!canSave} onPress={()=>void save()}>{attempt?'إعادة تأكيد حفظ العرض':'حفظ تعديل العرض'}</Button>
  <Button disabled={busy||submitting} onPress={onClose}>{attempt?'إغلاق التحرير دون تأكيد النتيجة':'إلغاء التحرير'}</Button>
 </YStack>;
}
