import { parseIntegerInput } from '@bthwani/api-client';
import { SharedOfferForm } from './SharedOfferForm';
import { FixedPackForm } from './FixedPackForm';
import { StockDetailPanel } from './StockDetailPanel';
import { OfferEditForm, type OfferUpdateOutcome } from './OfferEditForm';
import { useState,useRef } from 'react';
import type { CatalogAttempt } from './catalog-attempt';
import { Button, H3, Input, Paragraph, YStack } from 'tamagui';
import type { StockDetail, CatalogItem, CreateSharedOfferInput, CreateCatalogItemInput, UpdateCatalogItemInput } from '@bthwani/api-client';

type Props = {
 items: CatalogItem[];
 busy: boolean;
 pending: CatalogAttempt|null;
 creationBlocked: boolean;
 detail: StockDetail|null;
 onStock: (itemId:number)=>void;
 onCloseStock: ()=>void;
 onCreateShared: (itemId:number,input:CreateSharedOfferInput)=>Promise<'confirmed'|'rejected'|'unknown'>;
 onCreate: (input: CreateCatalogItemInput) => Promise<'confirmed'|'rejected'|'unknown'>;
 onUpdate: (itemId: number, input: UpdateCatalogItemInput) => Promise<OfferUpdateOutcome>;
};

export function CatalogPanel({ items, busy, pending, creationBlocked, detail, onStock, onCloseStock, onCreateShared, onCreate, onUpdate }: Props) {
 const privateAttempt=pending?.kind==='private'?pending.input:null;
 const sharedAttempt=pending?.kind==='shared'?pending:null;
 const [editingId,setEditingId]=useState<number|null>(null);
 const [sharedSource,setSharedSource]=useState<number|null>(sharedAttempt?.sourceItemId??null);
 const activeSharedSource=sharedAttempt?.sourceItemId??sharedSource;
 const [title,setTitle]=useState(privateAttempt?.title??'');
 const [unit,setUnit]=useState(privateAttempt?.unit??'');
 const [price,setPrice]=useState(privateAttempt?String(privateAttempt.priceMinor):'');
 const [currency,setCurrency]=useState(privateAttempt?.currency??'YER');
 const [stock,setStock]=useState(privateAttempt?String(privateAttempt.stockQty):'1');
 const [packForm,setPackForm]=useState(false);
 const [submitting,setSubmitting]=useState(false);
 const submittingRef=useRef(false);

 const parsedPrice=parseIntegerInput(price,0,Number.MAX_SAFE_INTEGER);
 const parsedStock=parseIntegerInput(stock,0,2147483647);
 const canSubmit=!busy&&!submitting&&!creationBlocked&&!sharedAttempt&&(!!privateAttempt||(!packForm&&
  typeof globalThis.crypto?.randomUUID==='function'&&title.trim().length>0&&unit.trim().length>0&&
  /^[A-Z]{3}$/.test(currency.trim())&&parsedPrice!==null&&parsedStock!==null));
 const formLocked=busy||submitting||creationBlocked||!!pending;

 async function submitNew(){
  if(!canSubmit||submittingRef.current)return;
  if(!privateAttempt&&(parsedPrice===null||parsedStock===null))return;
  const intent=privateAttempt??{
   requestId:globalThis.crypto.randomUUID(),title:title.trim(),unit:unit.trim(),
   priceMinor:parsedPrice!,currency:currency.trim(),stockQty:parsedStock!,available:true
  };
  submittingRef.current=true;setSubmitting(true);
  try{
   const outcome=await onCreate(intent);
   if(outcome==='confirmed'){
    setTitle('');setUnit('');setPrice('');setStock('1');
   }
  }finally{submittingRef.current=false;setSubmitting(false)}
 }

 return (
  <YStack gap="3">
   <H3 text="right">الكتالوج والأسعار</H3>
   {creationBlocked?<Paragraph text="right">توجد محاولة إنشاء غير مؤكدة في سياق آخر، أو لم يتم تأكيد سياق الحساب. حدّث المتاجر وارجع إلى المتجر المعني قبل إنشاء عرض جديد.</Paragraph>:null}
   {sharedAttempt&&!items.some(item=>item.id===sharedAttempt.sourceItemId)?<Paragraph text="right">لم يعد الصنف المصدر ظاهرًا. حدّث المتجر للتحقق من محاولة إنشاء العرض السابقة.</Paragraph>:null}
   {items.length === 0 ? (
    <Paragraph text="right">لا توجد أصناف في هذا المتجر بعد.</Paragraph>
   ) : (
    items.map(item => (
     <YStack key={item.id} testID={"catalog-offer-"+item.id} gap="2" p="3" borderWidth={1} borderColor="border-color" rounded="4">
      <Paragraph text="right">
       {item.title} — {item.unit} ({item.priceMinor} {item.currency})
      </Paragraph>
      <Paragraph text="right">
       المخزون: {item.stockQty} · {item.available ? 'متاح' : 'متوقف'}
      </Paragraph>
      <Button disabled={busy} onPress={()=>onStock(item.id)}>عرض المخزون — {item.title}</Button>
      {detail?.itemId===item.id?<StockDetailPanel detail={detail} busy={busy} onReload={()=>onStock(item.id)} onClose={onCloseStock}/>:null}
      <Button disabled={busy||creationBlocked||!!privateAttempt||activeSharedSource!==null} onPress={()=>setSharedSource(item.id)}>إنشاء عرض مشترك — {item.title}</Button>
      {activeSharedSource===item.id?<SharedOfferForm item={item} pending={sharedAttempt?.sourceItemId===item.id?sharedAttempt.input:null} busy={busy||creationBlocked||!!privateAttempt} onCreate={onCreateShared} onClose={()=>setSharedSource(null)}/>:null}
      {editingId===item.id?<OfferEditForm item={item} busy={busy} onSave={onUpdate} onClose={()=>setEditingId(null)}/>:<Button disabled={busy||editingId!==null} onPress={()=>setEditingId(item.id)}>تحرير العرض — {item.title}</Button>}
      <YStack flexDirection="row" gap="2">
       <Button
        disabled={busy||editingId===item.id}
        onPress={() =>
         onUpdate(item.id, {
          title: item.title,
          unit: item.unit,
          priceMinor: item.priceMinor,
          currency: item.currency,
          stockQty: item.stockQty,
          available: !item.available,
          revision: item.revision
         })
        }
       >
        {item.available ? 'إيقاف' : 'تفعيل'}
       </Button>
       <Button
        disabled={busy||editingId===item.id||item.stockQty>=2147483647}
        onPress={() =>
         onUpdate(item.id, {
          title: item.title,
          unit: item.unit,
          priceMinor: item.priceMinor,
          currency: item.currency,
          stockQty: item.stockQty + 1,
          available: item.available,
          revision: item.revision
         })
        }
       >
        +1 مخزون
       </Button>
      </YStack>
     </YStack>
    ))
   )}
   <YStack gap="2">
    <Paragraph text="right">إضافة صنف جديد</Paragraph>
    <Input text="right" aria-label="اسم المنتج" placeholder="اسم المنتج" value={title} onChangeText={setTitle} maxLength={120} disabled={formLocked} />
    {!pending&&!packForm?<Button disabled={formLocked} onPress={()=>setPackForm(true)}>حساب عبوات ثابتة القياس</Button>:null}
    {!pending&&packForm?<FixedPackForm busy={formLocked} currency={currency.trim()} onClose={()=>setPackForm(false)}
     onApply={pack=>{setUnit(pack.unit);setPrice(String(pack.priceMinor));setStock(String(pack.stockQty));setPackForm(false)}}/>:null}
    <Input text="right" aria-label="الوحدة" placeholder="الوحدة (مثل: رغيف)" value={unit} onChangeText={setUnit} maxLength={40} disabled={formLocked} />
    <Input text="right" direction="ltr" aria-label="السعر بالوحدة الصغرى" placeholder="السعر (مثل: 250)" value={price} onChangeText={setPrice} keyboardType="numeric" disabled={formLocked} />
    <Input text="right" direction="ltr" aria-label="العملة" placeholder="YER" value={currency} onChangeText={setCurrency} maxLength={3} autoCapitalize="characters" disabled={formLocked} />
    <Input text="right" direction="ltr" aria-label="الكمية المتوفرة" placeholder="الكمية" value={stock} onChangeText={setStock} keyboardType="numeric" disabled={formLocked} />
    {privateAttempt&&!submitting?<Paragraph text="right">لم تتأكد نتيجة إضافة المنتج. أعد المحاولة بالبيانات نفسها.</Paragraph>:null}
    <Button disabled={!canSubmit} onPress={()=>void submitNew()}>
     {privateAttempt?'إعادة تأكيد إضافة المنتج':'إضافة منتج'}
    </Button>
   </YStack>
  </YStack>
 );
}
