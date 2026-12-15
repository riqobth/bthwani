import { parseCatalogInteger } from './catalog-input';
import { SharedOfferForm } from './SharedOfferForm';
import { StockDetailPanel } from './StockDetailPanel';
import { useState } from 'react';
import { Button, H3, Input, Paragraph, YStack } from 'tamagui';
import type { StockDetail, CatalogItem, CreateSharedOfferInput, CreateCatalogItemInput, UpdateCatalogItemInput } from '@bthwani/api-client';

type Props = {
 items: CatalogItem[];
 busy: boolean;
 detail: StockDetail|null;
 onStock: (itemId:number)=>void;
 onCloseStock: ()=>void;
 onCreateShared: (itemId:number,input:CreateSharedOfferInput)=>Promise<'confirmed'|'rejected'|'unknown'>;
 onCreate: (input: CreateCatalogItemInput) => Promise<'confirmed'|'rejected'|'unknown'>;
 onUpdate: (itemId: number, input: UpdateCatalogItemInput) => void;
};

export function CatalogPanel({ items, busy, detail, onStock, onCloseStock, onCreateShared, onCreate, onUpdate }: Props) {
 const [sharedSource,setSharedSource]=useState<number|null>(null);
 const [title, setTitle] = useState('');
 const [unit, setUnit] = useState('');
 const [price, setPrice] = useState('');
 const [currency, setCurrency] = useState('YER');
 const [stock, setStock] = useState('1');
 const [pending,setPending]=useState<CreateCatalogItemInput|null>(null);
 const [submitting,setSubmitting]=useState(false);

 const parsedPrice=parseCatalogInteger(price,1,Number.MAX_SAFE_INTEGER);
 const parsedStock=parseCatalogInteger(stock,0,2147483647);
 const canSubmit=!busy&&!submitting&&(!!pending||(
  typeof globalThis.crypto?.randomUUID==='function'&&title.trim().length>0&&unit.trim().length>0&&
  /^[A-Z]{3}$/.test(currency.trim())&&parsedPrice!==null&&parsedStock!==null));
 const formLocked=busy||submitting||!!pending;

 async function submitNew(){
  if(!canSubmit)return;
  if(!pending&&(parsedPrice===null||parsedStock===null))return;
  const intent=pending??{
   requestId:globalThis.crypto.randomUUID(),title:title.trim(),unit:unit.trim(),
   priceMinor:parsedPrice!,currency:currency.trim(),stockQty:parsedStock!,available:true
  };
  setPending(intent);setSubmitting(true);
  try{
   const outcome=await onCreate(intent);
   if(outcome==='confirmed'){
    setPending(null);setTitle('');setUnit('');setPrice('');setStock('1');
   }else if(outcome==='rejected')setPending(null);
  }finally{setSubmitting(false)}
 }

 return (
  <YStack gap="3">
   <H3 text="right">الكتالوج والأسعار</H3>
   {items.length === 0 ? (
    <Paragraph text="right">لا توجد أصناف في هذا المتجر بعد.</Paragraph>
   ) : (
    items.map(item => (
     <YStack key={item.id} gap="2" p="3" borderWidth={1} borderColor="border-color" rounded="4">
      <Paragraph text="right">
       {item.title} — {item.unit} ({item.priceMinor} {item.currency})
      </Paragraph>
      <Paragraph text="right">
       المخزون: {item.stockQty} · {item.available ? 'متاح' : 'متوقف'}
      </Paragraph>
      <Button disabled={busy} onPress={()=>onStock(item.id)}>عرض المخزون — {item.title}</Button>
      {detail?.itemId===item.id?<StockDetailPanel detail={detail} busy={busy} onReload={()=>onStock(item.id)} onClose={onCloseStock}/>:null}
      <Button disabled={busy||sharedSource!==null} onPress={()=>setSharedSource(item.id)}>إنشاء عرض مشترك — {item.title}</Button>
      {sharedSource===item.id?<SharedOfferForm item={item} busy={busy} onCreate={onCreateShared} onClose={()=>setSharedSource(null)}/>:null}
      <YStack flexDirection="row" gap="2">
       <Button
        disabled={busy}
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
        disabled={busy}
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
    <Input text="right" aria-label="الوحدة" placeholder="الوحدة (مثل: رغيف)" value={unit} onChangeText={setUnit} maxLength={40} disabled={formLocked} />
    <Input text="right" direction="ltr" aria-label="السعر بالوحدة الصغرى" placeholder="السعر (مثل: 250)" value={price} onChangeText={setPrice} keyboardType="numeric" disabled={formLocked} />
    <Input text="right" direction="ltr" aria-label="العملة" placeholder="YER" value={currency} onChangeText={setCurrency} maxLength={3} autoCapitalize="characters" disabled={formLocked} />
    <Input text="right" direction="ltr" aria-label="الكمية المتوفرة" placeholder="الكمية" value={stock} onChangeText={setStock} keyboardType="numeric" disabled={formLocked} />
    {pending&&!submitting?<Paragraph text="right">لم تتأكد نتيجة إضافة المنتج. أعد المحاولة بالبيانات نفسها.</Paragraph>:null}
    <Button disabled={!canSubmit} onPress={()=>void submitNew()}>
     {pending?'إعادة تأكيد إضافة المنتج':'إضافة منتج'}
    </Button>
   </YStack>
  </YStack>
 );
}
