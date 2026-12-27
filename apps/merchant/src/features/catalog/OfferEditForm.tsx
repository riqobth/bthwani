import {CatalogExperience} from './CatalogExperience';
import { useRef, useState } from 'react';
import { Badge, Banner, Button, Card, ItemTitle, Field, Body, Row, Stack } from '@bthwani/ui-expo/components';
import { formatMoney,parseIntegerInput, type CatalogItem, type UpdateCatalogItemInput } from '@bthwani/api-client';
import type {GTINAccess} from './GTINLookup';
import {PrivateVariantImageEditor} from './PrivateVariantImageEditor';

export type OfferUpdateOutcome='confirmed'|'conflict'|'rejected'|'unknown';

type Props={
 item:CatalogItem;
 access:GTINAccess;
 busy:boolean;
 onSave:(itemId:number,input:UpdateCatalogItemInput)=>Promise<OfferUpdateOutcome>;
 onClose:()=>void;
};

function fields(item:CatalogItem){
 return {title:item.title,unit:item.unit,price:String(item.priceMinor),currency:item.currency,stock:String(item.stockQty),available:item.available};
}

export function OfferEditForm({item,access,busy,onSave,onClose}:Props){
 const [preview,setPreview]=useState(false);
 const [base,setBase]=useState(item);
 const [draft,setDraft]=useState(()=>fields(item));
 const [attempt,setAttempt]=useState<UpdateCatalogItemInput|null>(null);
 const [outcome,setOutcome]=useState<OfferUpdateOutcome|null>(null);
 const [submitting,setSubmitting]=useState(false);
 const [imagePending,setImagePending]=useState(false);
 const inFlight=useRef(false);
 const stale=item.revision!==base.revision;
 const price=parseIntegerInput(draft.price,0,Number.MAX_SAFE_INTEGER);
 const stock=parseIntegerInput(draft.stock,0,2147483647);
 const title=base.title,unit=draft.unit.trim(),currency=draft.currency.trim();
 const valid=unit.length>0&&[...unit].length<=40&&/^[A-Z]{3}$/.test(currency)&&price!==null&&stock!==null;
 const changed=unit!==base.unit||price!==base.priceMinor||currency!==base.currency||stock!==base.stockQty||draft.available!==base.available;
 const locked=busy||submitting||!!attempt||stale||imagePending;
 const canSave=!busy&&!submitting&&!imagePending&&(!!attempt||(!stale&&valid&&changed));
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
  const body=attempt??(price!==null&&stock!==null?{title,unit,priceMinor:price,currency,stockQty:stock,available:draft.available,revision:base.revision}:null);
  if(!body)return;
  inFlight.current=true;setSubmitting(true);setOutcome(null);setAttempt(body);
  try{
   const result=await onSave(item.id,body);
   if(result==='confirmed'){onClose();return}
   setOutcome(result);
   if(result!=='unknown')setAttempt(null);
  }finally{inFlight.current=false;setSubmitting(false)}
 }
 return <Card gap="md">
  <Row gap="xs" alignItems="center" justifyContent="space-between" flexWrap="wrap">
   <ItemTitle>تحرير العرض</ItemTitle>
   <Badge tone={draft.available?'success':'neutral'}>{draft.available?'متاح':'متوقف'}</Badge>
  </Row>
  <Body color="muted">النسخة {base.revision} • اسم المنتج والرصيد مشتركان بين عروض الصنف نفسه. السعر والتوفر لهذا العرض.</Body>
  <Stack gap="xs">
   <Body emphasis="strong">بيانات المنتج</Body>
   <Body>{base.title}</Body>
   <Body color="muted">تُدار هوية المنتج من لوحة المشغّل.</Body>
  </Stack>
  <PrivateVariantImageEditor access={access} itemId={item.id} blocked={busy||submitting||!!attempt||stale} onPendingChange={setImagePending}/>
  <Stack gap="xs">
   <Body emphasis="strong">السعر والتوفر</Body>
   <Body>السعر بالوحدة الصغرى</Body>
   <Field aria-label="سعر العرض المعدّل" keyboardType="numeric" value={draft.price} disabled={locked} onChangeText={v=>change('price',v)}/>
   <Body>العملة</Body>
   <Field aria-label="عملة العرض المعدّل" autoCapitalize="characters" maxLength={3} value={draft.currency} disabled={locked} onChangeText={v=>change('currency',v)}/>
   {price!==null?<Body>السعر المعروض: {formatMoney(price,currency)}</Body>:null}
   <Button disabled={locked} onPress={()=>change('available',!draft.available)}>{draft.available?'العرض متاح — إيقاف':'العرض متوقف — تفعيل'}</Button>
  </Stack>
  <Stack gap="xs">
   <Body emphasis="strong">المخزون</Body>
   <Body>الوحدة</Body>
   <Field aria-label="وحدة العرض المعدّلة" value={draft.unit} maxLength={40} disabled={locked} onChangeText={v=>change('unit',v)}/>
   {unit!==base.unit?<Body>تغيير الوحدة يتطلب إدخال رصيد جديد صريح؛ لا نحول الكمية السابقة تلقائيًا. قد تمنع العروض المشتركة أو الحجوزات أو الشحنات المفتوحة هذا التغيير.</Body>:null}
   <Body>الرصيد المتاح بعد التعديل</Body>
   <Field aria-label="كمية العرض المعدّلة" keyboardType="numeric" value={draft.stock} disabled={locked} onChangeText={v=>change('stock',v)}/>
   <Body>إدخال كمية جديدة يؤثر في الرصيد المشترك، ولا يغيّر حجوزات الطلبات السابقة.</Body>
  </Stack>
  {attempt&&outcome==='unknown'?<Banner tone="warning" role="alert">لم تتأكد نتيجة الحفظ. أعد تأكيد التعديل نفسه دون تغيير بياناته.</Banner>:null}
  {stale&&!attempt?<Stack gap="xs">
   <Banner tone="warning" role="alert">تغيّرت النسخة المعروضة. راجع البيانات الحالية قبل تعديلها مجددًا.</Banner>
   <Button disabled={busy||submitting} onPress={reload}>تحميل النسخة الحالية</Button>
  </Stack>:null}
  {outcome==='conflict'&&!stale?<Banner tone="warning" role="alert">لم يُقبل التعديل. راجع الوحدة والحجوزات والشحنات المفتوحة والعروض المشتركة أو حدّث المتجر.</Banner>:null}
  {!valid&&!attempt?<Body color="muted">أدخل اسمًا ووحدة وعملة صحيحة وسعرًا وكمية صحيحين دون كسور.</Body>:null}
  <Button disabled={locked||!valid||!draft.available} onPress={()=>setPreview(true)}>تجربة المنتج</Button>
  {preview&&valid&&price!==null&&stock!==null?<CatalogExperience imageAccess={access} onClose={()=>setPreview(false)}
   item={{id:item.id,storeId:item.storeId,title,unit,priceMinor:price,currency,stockQty:stock}}/>:null}
  <Button variant="primary" disabled={!canSave} onPress={()=>void save()}>{attempt?'إعادة تأكيد حفظ العرض':'حفظ تعديل العرض'}</Button>
  <Button disabled={busy||submitting||imagePending} onPress={onClose}>{attempt?'إغلاق التحرير دون تأكيد النتيجة':'إلغاء التحرير'}</Button>
 </Card>;
}
