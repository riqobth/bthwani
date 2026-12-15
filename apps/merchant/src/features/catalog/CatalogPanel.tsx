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
 onCreate: (input: CreateCatalogItemInput) => void;
 onUpdate: (itemId: number, input: UpdateCatalogItemInput) => void;
};

export function CatalogPanel({ items, busy, detail, onStock, onCloseStock, onCreateShared, onCreate, onUpdate }: Props) {
 const [sharedSource,setSharedSource]=useState<number|null>(null);
 const [title, setTitle] = useState('');
 const [unit, setUnit] = useState('');
 const [price, setPrice] = useState('');
 const [currency, setCurrency] = useState('YER');
 const [stock, setStock] = useState('1');

 const parsedPrice = Number(price);
 const parsedStock = Number(stock);
 const canSubmit =
  !busy &&
  typeof globalThis.crypto?.randomUUID === 'function' &&
  title.trim().length > 0 &&
  unit.trim().length > 0 &&
  /^[A-Z]{3}$/.test(currency.trim()) &&
  Number.isSafeInteger(parsedPrice) &&
  parsedPrice >= 1 &&
  Number.isInteger(parsedStock) &&
  parsedStock >= 0 &&
  parsedStock <= 2147483647;

 function submitNew() {
  if (!canSubmit) return;
  onCreate({
   requestId: globalThis.crypto.randomUUID(),
   title: title.trim(),
   unit: unit.trim(),
   priceMinor: parsedPrice,
   currency: currency.trim(),
   stockQty: parsedStock,
   available: true
  });
  setTitle('');
  setUnit('');
  setPrice('');
  setStock('1');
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
    <Input text="right" aria-label="اسم المنتج" placeholder="اسم المنتج" value={title} onChangeText={setTitle} maxLength={120} disabled={busy} />
    <Input text="right" aria-label="الوحدة" placeholder="الوحدة (مثل: رغيف)" value={unit} onChangeText={setUnit} maxLength={40} disabled={busy} />
    <Input text="right" direction="ltr" aria-label="السعر بالوحدة الصغرى" placeholder="السعر (مثل: 250)" value={price} onChangeText={setPrice} keyboardType="numeric" disabled={busy} />
    <Input text="right" direction="ltr" aria-label="العملة" placeholder="YER" value={currency} onChangeText={setCurrency} maxLength={3} autoCapitalize="characters" disabled={busy} />
    <Input text="right" direction="ltr" aria-label="الكمية المتوفرة" placeholder="الكمية" value={stock} onChangeText={setStock} keyboardType="numeric" disabled={busy} />
    <Button disabled={!canSubmit} onPress={submitNew}>
     إضافة منتج
    </Button>
   </YStack>
  </YStack>
 );
}
