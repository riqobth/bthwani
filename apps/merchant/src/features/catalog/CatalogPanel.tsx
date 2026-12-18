import type { CatalogItem,CreateCatalogItemInput,CreateSharedOfferInput,UpdateCatalogItemInput } from '@bthwani/api-client';
import { parseIntegerInput } from '@bthwani/api-client';
import { Body,Button,Field,SectionTitle,Stack } from '@bthwani/ui-expo/components';
import { useMemo,useRef,useState } from 'react';
import {Platform} from 'react-native';
import {nativeStockTransferEnvironment} from '../inventory/stock-transfer-slot';
import {nativeStockTransferStorage,webStockTransferStorage} from '../inventory/stock-transfer-storage';
import {catalogBatchSlot} from './catalog-batch-slot';
import {CatalogExportPanel} from './CatalogExportPanel';
import { StockDetailPanel,type ReadStockHistory,type StockInspection } from '../inventory/StockDetailPanel';
import type { StockLocationActions } from '../inventory/StockTransferPanel';
import { merchantRequestId,supportsMerchantRequestId } from '../request-id';
import type { CatalogAttempt } from './catalog-attempt';
import {CatalogImageEditor} from './CatalogImageEditor';
import {GTINEditor,GTINLookup,type GTINAccess} from './GTINPanel';
import { CatalogDocumentImport } from './CatalogDocumentImport';
import { FixedPackForm } from './FixedPackForm';
import { OfferEditForm,type OfferUpdateOutcome } from './OfferEditForm';
import { SharedOfferForm } from './SharedOfferForm';

type Props = {
 items: CatalogItem[];
 gtinAccess:GTINAccess;
 busy: boolean;
 pending: CatalogAttempt|null;
 creationBlocked: boolean;
 detail: StockInspection|null;
 onStock: (itemId:number)=>void;
 onCloseStock: ()=>void;
 stockHistory: ReadStockHistory;
 stockLocations: StockLocationActions;
 onCreateShared: (itemId:number,input:CreateSharedOfferInput)=>Promise<'confirmed'|'rejected'|'unknown'>;
 onCreate: (input: CreateCatalogItemInput) => Promise<'confirmed'|'rejected'|'unknown'>;
 onBatch: (inputs:readonly CreateCatalogItemInput[],confirmed:(input:CreateCatalogItemInput)=>void)=>Promise<'confirmed'|'rejected'|'unknown'>;
 onUpdate: (itemId: number, input: UpdateCatalogItemInput) => Promise<OfferUpdateOutcome>;
};

export function CatalogPanel({ items, gtinAccess, busy, pending, creationBlocked, detail, onStock, onCloseStock, stockHistory, stockLocations, onCreateShared, onCreate, onBatch, onUpdate }: Props) {
 const privateAttempt=pending?.kind==='private'?pending.input:null;
 const sharedAttempt=pending?.kind==='shared'?pending:null;
 const [editingId,setEditingId]=useState<number|null>(null);
 const [gtinItem,setGtinItem]=useState<number|null>(null);
 const [imageItem,setImageItem]=useState<number|null>(null);
 const [sharedSource,setSharedSource]=useState<number|null>(sharedAttempt?.sourceItemId??null);
 const activeSharedSource=sharedAttempt?.sourceItemId??sharedSource;
 const [title,setTitle]=useState(privateAttempt?.title??'');
 const [unit,setUnit]=useState(privateAttempt?.unit??'');
 const [price,setPrice]=useState(privateAttempt?String(privateAttempt.priceMinor):'');
 const [currency,setCurrency]=useState(privateAttempt?.currency??'YER');
 const [stock,setStock]=useState(privateAttempt?String(privateAttempt.stockQty):'1');
 const [available,setAvailable]=useState(privateAttempt?.available??true);
 const [packForm,setPackForm]=useState(false);
 const [documentForm,setDocumentForm]=useState(false);
 const [submitting,setSubmitting]=useState(false);
 const submittingRef=useRef(false);
 const scope=gtinAccess.client.context(gtinAccess.session);
 const batchSlot=useMemo(()=>{
  if(!scope)return null;
  try{
   const environment=Platform.OS==='web'?undefined:nativeStockTransferEnvironment(
    process.env.EXPO_PUBLIC_API_URL??'',process.env.EXPO_PUBLIC_IDENTITY_URL??'');
   return catalogBatchSlot(scope,gtinAccess.storeId,Platform.OS==='web'?webStockTransferStorage:nativeStockTransferStorage,environment);
  }catch{return null}
 },[scope,gtinAccess.storeId]);

 const parsedPrice=parseIntegerInput(price,0,Number.MAX_SAFE_INTEGER);
 const parsedStock=parseIntegerInput(stock,0,2147483647);
 const canSubmit=!busy&&!submitting&&!creationBlocked&&!sharedAttempt&&(!!privateAttempt||(!packForm&&
  supportsMerchantRequestId()&&title.trim().length>0&&unit.trim().length>0&&
  /^[A-Z]{3}$/.test(currency.trim())&&parsedPrice!==null&&parsedStock!==null));
 const formLocked=busy||submitting||creationBlocked||!!pending;

 async function submitNew(){
  if(!canSubmit||submittingRef.current)return;
  if(!privateAttempt&&(parsedPrice===null||parsedStock===null))return;
  const intent=privateAttempt??{
   requestId:merchantRequestId(),title:title.trim(),unit:unit.trim(),
   priceMinor:parsedPrice!,currency:currency.trim(),stockQty:parsedStock!,available
  };
  submittingRef.current=true;setSubmitting(true);
  try{
   const outcome=await onCreate(intent);
   if(outcome==='confirmed'){
    setTitle('');setUnit('');setPrice('');setStock('1');setAvailable(true);
   }
  }finally{submittingRef.current=false;setSubmitting(false)}
 }

 return (
  <Stack gap="md">
   <SectionTitle>الكتالوج والأسعار</SectionTitle>
   <CatalogExportPanel access={gtinAccess} busy={busy}/>
   <GTINLookup access={gtinAccess} items={items} onStock={onStock}/>
   {creationBlocked?<Body>توجد محاولة إنشاء غير مؤكدة في سياق آخر، أو لم يتم تأكيد سياق الحساب. حدّث المتاجر وارجع إلى المتجر المعني قبل إنشاء عرض جديد.</Body>:null}
   {sharedAttempt&&!items.some(item=>item.id===sharedAttempt.sourceItemId)?<Body>لم يعد الصنف المصدر ظاهرًا. حدّث المتجر للتحقق من محاولة إنشاء العرض السابقة.</Body>:null}
   {items.length === 0 ? (
    <Body>لا توجد أصناف في هذا المتجر بعد.</Body>
   ) : (
    items.map(item => (
     <Stack key={item.id} testID={"catalog-offer-"+item.id} gap="sm" padding="md" borderWidth={1} borderColor="border" radius="medium">
      <Body>
       {item.title} — {item.unit} ({item.priceMinor} {item.currency})
      </Body>
      <Body>
       المخزون: {item.stockQty} · {item.available ? 'متاح' : 'متوقف'}
      </Body>
      {imageItem===item.id?<CatalogImageEditor access={gtinAccess} itemId={item.id} onClose={()=>setImageItem(null)}/>:
       <Button variant="secondary" disabled={busy||imageItem!==null||!gtinAccess.active} onPress={()=>setImageItem(item.id)}>إدارة صورة المنتج</Button>}
      {gtinItem===item.id?<GTINEditor access={gtinAccess} itemId={item.id} onClose={()=>setGtinItem(null)}/>:
       <Button variant="secondary" disabled={busy||gtinItem!==null||!gtinAccess.active} onPress={()=>setGtinItem(item.id)}>إدارة الباركود</Button>}
      <Button disabled={busy} onPress={()=>onStock(item.id)}>عرض المخزون — {item.title}</Button>
      {detail?.itemId===item.id?<StockDetailPanel result={detail.result} busy={busy} onReload={()=>onStock(item.id)} onClose={onCloseStock} history={stockHistory} locations={stockLocations}/>:null}
      <Button disabled={busy||creationBlocked||!!privateAttempt||activeSharedSource!==null} onPress={()=>setSharedSource(item.id)}>إنشاء عرض مشترك — {item.title}</Button>
      {activeSharedSource===item.id?<SharedOfferForm item={item} pending={sharedAttempt?.sourceItemId===item.id?sharedAttempt.input:null} busy={busy||creationBlocked||!!privateAttempt} onCreate={onCreateShared} onClose={()=>setSharedSource(null)}/>:null}
      {editingId===item.id?<OfferEditForm item={item} busy={busy} onSave={onUpdate} onClose={()=>setEditingId(null)}/>:<Button disabled={busy||editingId!==null} onPress={()=>setEditingId(item.id)}>تحرير العرض — {item.title}</Button>}
      <Stack flexDirection="row" gap="sm">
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
      </Stack>
     </Stack>
    ))
   )}
   <Stack gap="sm">
    <Body>إضافة صنف جديد</Body>
    {!pending&&!packForm&&!documentForm?<Button disabled={formLocked} onPress={()=>setDocumentForm(true)}>اختيار مستند أصناف</Button>:null}
    {documentForm?<CatalogDocumentImport busy={busy||submitting||creationBlocked} pending={!!pending} slot={batchSlot} onBatch={onBatch} onClose={()=>setDocumentForm(false)}
     onApply={row=>{setTitle(row.title);setUnit(row.unit);setPrice(String(row.priceMinor));setCurrency(row.currency);setStock(String(row.stockQty));setAvailable(row.available);setDocumentForm(false)}}/>:null}
    <Field aria-label="اسم المنتج" placeholder="اسم المنتج" value={title} onChangeText={setTitle} maxLength={120} disabled={formLocked} />
    {!pending&&!packForm&&!documentForm?<Button disabled={formLocked} onPress={()=>setPackForm(true)}>حساب عبوات ثابتة القياس</Button>:null}
    {!pending&&packForm?<FixedPackForm busy={formLocked} currency={currency.trim()} onClose={()=>setPackForm(false)}
     onApply={pack=>{setUnit(pack.unit);setPrice(String(pack.priceMinor));setStock(String(pack.stockQty));setPackForm(false)}}/>:null}
    <Field aria-label="الوحدة" placeholder="الوحدة (مثل: رغيف)" value={unit} onChangeText={setUnit} maxLength={40} disabled={formLocked} />
    <Field aria-label="السعر بالوحدة الصغرى" placeholder="السعر (مثل: 250)" value={price} onChangeText={setPrice} keyboardType="numeric" disabled={formLocked} />
    <Field aria-label="العملة" placeholder="YER" value={currency} onChangeText={setCurrency} maxLength={3} autoCapitalize="characters" disabled={formLocked} />
    <Field aria-label="الكمية المتوفرة" placeholder="الكمية" value={stock} onChangeText={setStock} keyboardType="numeric" disabled={formLocked} />
    <Button disabled={formLocked} selected={available} onPress={()=>setAvailable(v=>!v)}>{available?'العرض متاح عند الإنشاء':'العرض متوقف عند الإنشاء'}</Button>
    {privateAttempt&&!submitting?<Body>لم تتأكد نتيجة إضافة المنتج. أعد المحاولة بالبيانات نفسها.</Body>:null}
    <Button disabled={!canSubmit} onPress={()=>void submitNew()}>
     {privateAttempt?'إعادة تأكيد إضافة المنتج':'إضافة منتج'}
    </Button>
   </Stack>
  </Stack>
 );
}
