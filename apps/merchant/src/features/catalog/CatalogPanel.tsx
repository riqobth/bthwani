import type { CatalogItem,CreateCatalogItemInput,CreateSharedOfferInput,UpdateCatalogItemInput } from '@bthwani/api-client';
import { formatMoney,parseIntegerInput } from '@bthwani/api-client';
import Feather from '@expo/vector-icons/Feather';
import { Badge,Banner,Body,Button,Card,EmptyState,Field,ItemTitle,Row,SectionTitle,Stack } from '@bthwani/ui-expo/components';
import { useDesignTheme } from '@bthwani/ui-expo/theme';
import { useMemo,useRef,useState } from 'react';
import {Platform,View,useWindowDimensions} from 'react-native';
import {nativeStockTransferEnvironment} from '../inventory/stock-transfer-slot';
import {nativeStockTransferStorage,webStockTransferStorage} from '../inventory/stock-transfer-storage';
import {catalogBatchSlot} from './catalog-batch-slot';
import {catalogPage,catalogPageSize,catalogNeedingStockReview,filterCatalog,orderCatalog,type CatalogOrder} from './catalog-list';
import {CatalogExportPanel} from './CatalogExportPanel';
import { StockDetailPanel,type ReadStockHistory,type StockInspection } from '../inventory/StockDetailPanel';
import type { StockLocationActions } from '../inventory/StockTransferPanel';
import type {StockCountActions} from '../inventory/StockCountPanel';
import type {StockReceivingActions} from '../inventory/StockReceivingPanel';
import { merchantRequestId,supportsMerchantRequestId } from '../request-id';
import type { CatalogAttempt } from './catalog-attempt';
import {CatalogImageEditor} from './CatalogImageEditor';
import {GTINEditor,GTINLookup,type GTINAccess} from './GTINPanel';
import { CatalogDocumentImport } from './CatalogDocumentImport';
import { FixedPackForm } from './FixedPackForm';
import { OfferEditForm,type OfferUpdateOutcome } from './OfferEditForm';
import { SharedCataloguePicker } from './SharedCataloguePicker';
import { AdditionalOfferForm } from './AdditionalOfferForm';

type Props = {
 items: CatalogItem[];
 gtinAccess:GTINAccess;
 busy: boolean;
 pending: CatalogAttempt|null;
 creationBlocked: boolean;
 detail: StockInspection|null;
 onCatalogueChanged: ()=>Promise<void>;
 onStock: (itemId:number)=>void;
 onCloseStock: ()=>void;
 stockHistory: ReadStockHistory;
 stockLocations: StockLocationActions;
 stockCounts: StockCountActions;
 stockReceiving: StockReceivingActions;
 onCreateShared: (itemId:number,input:CreateSharedOfferInput)=>Promise<'confirmed'|'rejected'|'unknown'>;
 onCreate: (input: CreateCatalogItemInput) => Promise<'confirmed'|'rejected'|'unknown'>;
 onBatch: (inputs:readonly CreateCatalogItemInput[],confirmed:(input:CreateCatalogItemInput)=>void)=>Promise<'confirmed'|'rejected'|'unknown'>;
 onUpdate: (itemId: number, input: UpdateCatalogItemInput) => Promise<OfferUpdateOutcome>;
};

export function CatalogPanel({ items, gtinAccess, busy, pending, creationBlocked, detail, onStock, onCloseStock, stockHistory, stockLocations, stockCounts, stockReceiving, onCreateShared, onCreate, onBatch, onUpdate, onCatalogueChanged }: Props) {
 const theme=useDesignTheme();
 const privateAttempt=pending?.kind==='private'?pending.input:null;
 const sharedAttempt=pending?.kind==='shared'?pending:null;
 const [editingId,setEditingId]=useState<number|null>(null);
 const [actionsId,setActionsId]=useState<number|null>(null);
 const [gtinItem,setGtinItem]=useState<number|null>(null);
 const [linkItem,setLinkItem]=useState<number|null>(null);
 const [editorCode,setEditorCode]=useState('');
 const [suggestedCode,setSuggestedCode]=useState('');
 const [pendingLink,setPendingLink]=useState<{input:CreateCatalogItemInput;code:string}|null>(null);
 const [linkBusy,setLinkBusy]=useState(false);
 const [imageItem,setImageItem]=useState<number|null>(null);
 const [sharedSource,setSharedSource]=useState<number|null>(sharedAttempt?.sourceItemId??null);
 const activeSharedSource=sharedAttempt?.sourceItemId??sharedSource;
 const [title,setTitle]=useState(privateAttempt?.title??'');
 const [unit,setUnit]=useState(privateAttempt?.unit??'');
 const [price,setPrice]=useState(privateAttempt?String(privateAttempt.priceMinor):'');
 const [currency,setCurrency]=useState(privateAttempt?.currency??'YER');
 const [stock,setStock]=useState(privateAttempt?String(privateAttempt.stockQty):'1');
 const [available,setAvailable]=useState(privateAttempt?.available??true);
 const [sharedCatalogueOpen,setSharedCatalogueOpen]=useState(false);
 const [packForm,setPackForm]=useState(false);
 const [documentForm,setDocumentForm]=useState(false);
 const [query,setQuery]=useState('');
 const [stockReview,setStockReview]=useState(false);
 const [lookupOpen,setLookupOpen]=useState(false);
 const [page,setPage]=useState(0);
 const [order,setOrder]=useState<CatalogOrder>('original');
 const [orderOpen,setOrderOpen]=useState(false);
 const wideGrid=useWindowDimensions().width>=960;
 const activeItem=editingId??gtinItem??imageItem??linkItem??activeSharedSource;
 const listLocked=activeItem!==null;
 const ordered=useMemo(()=>orderCatalog(items,order),[items,order]);
 const needsStock=useMemo(()=>catalogNeedingStockReview(items),[items]);
 const filtered=useMemo(()=>filterCatalog(stockReview?catalogNeedingStockReview(ordered):ordered,query),[ordered,query,stockReview]);
 const visible=catalogPage(filtered,page,activeItem);
 function search(value:string){
  if(listLocked)return;
  setQuery(value);setPage(0);setActionsId(null);onCloseStock();
 }
 function changePage(next:number){
  if(listLocked)return;
  setPage(next);setActionsId(null);onCloseStock();
 }
 function revealStock(id:number){
  if(listLocked)return;
  setQuery('');setStockReview(false);setActionsId(null);
  setPage(Math.max(0,Math.floor(ordered.findIndex(item=>item.id===id)/catalogPageSize)));
  onStock(id);
 }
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
 const canSubmit=!busy&&!submitting&&!creationBlocked&&!sharedAttempt&&!pendingLink&&(!!privateAttempt||(!packForm&&
  supportsMerchantRequestId()&&title.trim().length>0&&unit.trim().length>0&&
  /^[A-Z]{3}$/.test(currency.trim())&&parsedPrice!==null&&parsedStock!==null));
 const formLocked=busy||submitting||creationBlocked||!!pending||!!pendingLink;

 async function openImportedBarcode(link:{input:CreateCatalogItemInput;code:string}){
  if(linkBusy||!gtinAccess.active)return;
  setLinkBusy(true);
  try{
   const receipt=await gtinAccess.client.itemCreationReceipt(gtinAccess.session,gtinAccess.storeId,link.input);
   setQuery('');setStockReview(false);setActionsId(null);onCloseStock();
   setEditorCode(link.code);setGtinItem(receipt.itemId);setPendingLink(null);
  }catch{/* Keep the original receipt and code available for retry. */}
  finally{setLinkBusy(false)}
 }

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
    if(suggestedCode){
     const link={input:intent,code:suggestedCode};
     setSuggestedCode('');setPendingLink(link);await openImportedBarcode(link);
    }
   }
  }finally{submittingRef.current=false;setSubmitting(false)}
 }

 return (
  <Stack gap="md">
   <SectionTitle>الكتالوج والأسعار</SectionTitle>
   <Stack gap="sm">
    <Field label="البحث في الكتالوج" aria-label="البحث في الكتالوج" placeholder="ابحث بالاسم أو الوحدة أو العملة" value={query} onChangeText={search} disabled={listLocked}/>
    {query?<Button variant="ghost" disabled={listLocked} onPress={()=>search('')}>مسح البحث</Button>:null}
    <Body role="status">{filtered.length} من {items.length} صنف</Body>
    {listLocked?<Body>أغلق محرر الصنف لتغيير البحث أو الصفحة.</Body>:null}
   </Stack>
   <Row alignItems="center" gap="sm" flexWrap="wrap">
    <Button variant="secondary" expanded={orderOpen} onPress={()=>setOrderOpen(v=>!v)}>ترتيب الكتالوج</Button>
    {order!=='original'?<Badge tone="accent">
     {{original:'الترتيب الأصلي',name:'حسب الاسم',quantity:'الأقل مخزونًا أولًا'}[order]}
    </Badge>:null}
   </Row>
   {orderOpen?<Row gap="xs" flexWrap="wrap">
    {([['original','الترتيب الأصلي'],['name','حسب الاسم'],['quantity','الأقل مخزونًا أولًا']] as const).map(([value,label])=>
     <Button key={value} compact selected={order===value} disabled={listLocked} variant={order===value?'tonal':'ghost'}
      onPress={()=>{setOrder(value);setPage(0);setActionsId(null);onCloseStock();setOrderOpen(false)}}>{label}</Button>)}
   </Row>:null}
   <Button variant={stockReview?'tonal':'secondary'} selected={stockReview} disabled={listLocked}
    onPress={()=>{setStockReview(v=>!v);setPage(0);setActionsId(null);onCloseStock()}}>
    {stockReview?'عرض جميع المنتجات':`مراجعة المخزون المنخفض (${needsStock.length})`}
   </Button>
   <Button variant="secondary" expanded={lookupOpen} onPress={()=>setLookupOpen(v=>!v)}>البحث بباركود المنتج</Button>
   {lookupOpen?<GTINLookup access={gtinAccess} items={items} onStock={revealStock} canOpenStock={!listLocked}/>:null}
   {creationBlocked?<Banner tone="warning">توجد محاولة إنشاء غير مؤكدة في سياق آخر، أو لم يتم تأكيد سياق الحساب. حدّث المتاجر وارجع إلى المتجر المعني قبل إنشاء عرض جديد.</Banner>:null}
   {sharedAttempt&&!items.some(item=>item.id===sharedAttempt.sourceItemId)?<Banner tone="warning">لم يعد الصنف المصدر ظاهرًا. حدّث المتجر للتحقق من محاولة إنشاء العرض السابقة.</Banner>:null}
   {items.length === 0 ? (
    <EmptyState icon={<Feather name="box" size={24} color={theme.accent}/>} title="لا توجد أصناف في هذا المتجر بعد."/>
   ) : filtered.length===0?(
    <EmptyState icon={<Feather name="search" size={24} color={theme.accent}/>} role="status" title="لا توجد نتائج مطابقة للبحث."
     action={query?<Button variant="ghost" disabled={listLocked} onPress={()=>search('')}>مسح البحث</Button>:undefined}/>
   ) : (
    <View style={{flexDirection:wideGrid?'row':'column',flexWrap:'wrap',gap:12}}>
    {visible.items.map(item => {
     const expanded=editingId===item.id||gtinItem===item.id||imageItem===item.id||activeSharedSource===item.id||detail?.itemId===item.id||actionsId===item.id;
     return (
     <View key={item.id} style={{width:wideGrid&&!expanded?'49%':'100%'}}>
     <Card testID={"catalog-offer-"+item.id} gap="sm">
      <ItemTitle>{item.title}</ItemTitle>
      <Body size="caption">{item.unit} · {formatMoney(item.priceMinor,item.currency)} · المخزون {item.stockQty} · {item.available?'متاح':'متوقف'}</Body>
      <Row gap="xs" flexWrap="wrap">
       <Badge tone={item.available?'success':'warning'}>{item.available?'متاح للبيع':'موقوف مؤقتًا'}</Badge>
       {item.stockAttention==='empty'?<Badge tone="danger">نفد المخزون</Badge>:
        item.stockAttention==='low'?<Badge tone="warning">مخزون منخفض</Badge>:null}
      </Row>
      <Stack flexDirection="row" flexWrap="wrap" gap="sm">
       {editingId!==item.id?<Button disabled={busy||editingId!==null} onPress={()=>setEditingId(item.id)}>تحرير العرض — {item.title}</Button>:null}
       <Button disabled={busy} onPress={()=>onStock(item.id)}>عرض المخزون — {item.title}</Button>
       <Button variant="ghost" expanded={actionsId===item.id} onPress={()=>setActionsId(current=>current===item.id?null:item.id)}>إجراءات إضافية — {item.title}</Button>
      </Stack>
      {actionsId===item.id?<Stack gap="sm">
       <Stack flexDirection="row" flexWrap="wrap" gap="sm">
        {imageItem!==item.id?<Button variant="secondary" disabled={busy||imageItem!==null||!gtinAccess.active} onPress={()=>setImageItem(item.id)}>إدارة صورة المنتج</Button>:null}
        {!item.sharedVariantId&&gtinItem!==item.id?<Button variant="secondary" disabled={busy||gtinItem!==null||!gtinAccess.active} onPress={()=>setGtinItem(item.id)}>إدارة الباركود</Button>:null}
        {!item.sharedVariantId&&linkItem!==item.id?<Button variant="secondary" disabled={busy||activeItem!==null||!gtinAccess.active} onPress={()=>setLinkItem(item.id)}>ربط بالكتالوج المشترك</Button>:null}
        {activeSharedSource!==item.id?<Button disabled={busy||creationBlocked||!!privateAttempt||activeSharedSource!==null} onPress={()=>setSharedSource(item.id)}>إنشاء عرض إضافي بالمخزون نفسه — {item.title}</Button>:null}
       </Stack>
      </Stack>:null}
      {imageItem===item.id?<CatalogImageEditor access={gtinAccess} itemId={item.id} onClose={()=>setImageItem(null)}/>:null}
      {linkItem===item.id?<Stack gap="sm">
       <SharedCataloguePicker access={gtinAccess} blocked={busy||creationBlocked||!!pending} linkItem={item}
        onChanged={async()=>{await onCatalogueChanged();setLinkItem(null)}}/>
       <Button variant="secondary" disabled={busy} onPress={()=>setLinkItem(null)}>إغلاق الربط</Button>
      </Stack>:null}
        {gtinItem===item.id?<GTINEditor access={gtinAccess} itemId={item.id} initialCode={editorCode} onClose={()=>{setGtinItem(null);setEditorCode('')}}/>:null}
      {detail?.itemId===item.id?<StockDetailPanel result={detail.result} busy={busy} onReload={()=>onStock(item.id)} onClose={onCloseStock} history={stockHistory} locations={stockLocations} counts={stockCounts} receiving={stockReceiving}/>:null}
      {activeSharedSource===item.id?<AdditionalOfferForm item={item} pending={sharedAttempt?.sourceItemId===item.id?sharedAttempt.input:null} busy={busy||creationBlocked||!!privateAttempt} onCreate={onCreateShared} onClose={()=>setSharedSource(null)}/>:null}
      {editingId===item.id?<OfferEditForm item={item} busy={busy} onSave={onUpdate} onClose={()=>setEditingId(null)}/>:null}
      {actionsId===item.id?<Stack flexDirection="row" flexWrap="wrap" gap="sm">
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
      </Stack>:null}
     </Card>
     </View>
     );
    })}
    </View>
   )}
   {visible.count>1?<Stack gap="sm">
    <Body role="status">الصفحة {visible.index+1} من {visible.count}</Body>
    <Stack flexDirection="row" gap="sm">
     <Button variant="secondary" disabled={listLocked||visible.index===0} onPress={()=>changePage(visible.index-1)}>الصفحة السابقة</Button>
     <Button variant="secondary" disabled={listLocked||visible.index>=visible.count-1} onPress={()=>changePage(visible.index+1)}>الصفحة التالية</Button>
    </Stack>
   </Stack>:null}
   <CatalogExportPanel access={gtinAccess} busy={busy}/>
   <Card gap="sm">
    <ItemTitle>إضافة صنف جديد</ItemTitle>
    {!pending&&!packForm&&!documentForm?<Button variant="secondary" expanded={sharedCatalogueOpen} disabled={formLocked}
     onPress={()=>setSharedCatalogueOpen(v=>!v)}>إضافة من الكتالوج المشترك</Button>:null}
    {sharedCatalogueOpen&&!pending?<SharedCataloguePicker access={gtinAccess} blocked={busy||creationBlocked||!!pending}
     onChanged={async()=>{await onCatalogueChanged();setSharedCatalogueOpen(false)}}/>:null}
    {sharedCatalogueOpen?<Body>لإضافة صنف غير موجود في الكتالوج المشترك، أدخل بيانات منتج خاص أدناه.</Body>:null}
    {!pending&&!packForm&&!documentForm?<Button disabled={formLocked} onPress={()=>setDocumentForm(true)}>اختيار مستند أصناف</Button>:null}
    {documentForm?<CatalogDocumentImport busy={busy||submitting||creationBlocked} pending={!!pending} slot={batchSlot} items={items} access={gtinAccess}
     onInspect={id=>{setDocumentForm(false);revealStock(id)}} onBatch={onBatch} onClose={()=>setDocumentForm(false)}
     onApply={row=>{setTitle(row.title);setUnit(row.unit);setPrice(String(row.priceMinor));setCurrency(row.currency);setStock(String(row.stockQty));setAvailable(row.available);setSuggestedCode(row.gtin??'');setDocumentForm(false)}}/>:null}
    {suggestedCode?<Stack gap="xs">
     <Body color="warning">باركود مقترح للربط بعد إنشاء الصنف: {suggestedCode}</Body>
     <Button variant="ghost" disabled={formLocked} onPress={()=>setSuggestedCode('')}>إزالة اقتراح الباركود</Button>
    </Stack>:null}
    {pendingLink?<Stack gap="sm">
     <Body color="warning">أُنشئ الصنف. تعذّرت قراءة إيصال الإنشاء لفتح ربط الباركود {pendingLink.code}.</Body>
     <Button disabled={linkBusy||!gtinAccess.active} onPress={()=>void openImportedBarcode(pendingLink)}>إعادة فتح ربط الباركود</Button>
     <Button variant="ghost" disabled={linkBusy} onPress={()=>setPendingLink(null)}>إغلاق دون ربط الباركود</Button>
    </Stack>:null}
    <Field aria-label="اسم المنتج" placeholder="اسم المنتج" value={title} onChangeText={setTitle} maxLength={120} disabled={formLocked} />
    {!pending&&!packForm&&!documentForm?<Button disabled={formLocked} onPress={()=>setPackForm(true)}>حساب عبوات ثابتة القياس</Button>:null}
    {!pending&&packForm?<FixedPackForm busy={formLocked} currency={currency.trim()} onClose={()=>setPackForm(false)}
     onApply={pack=>{setUnit(pack.unit);setPrice(String(pack.priceMinor));setStock(String(pack.stockQty));setPackForm(false)}}/>:null}
    <Field aria-label="الوحدة" placeholder="الوحدة (مثل: رغيف)" value={unit} onChangeText={setUnit} maxLength={40} disabled={formLocked} />
    <Field aria-label="السعر بالوحدة الصغرى" placeholder="السعر (مثل: 250)" value={price} onChangeText={setPrice} keyboardType="numeric" disabled={formLocked} />
    <Field aria-label="العملة" placeholder="YER" value={currency} onChangeText={setCurrency} maxLength={3} autoCapitalize="characters" disabled={formLocked} />
    {parsedPrice!==null?<Body>السعر المعروض: {formatMoney(parsedPrice,currency.trim())}</Body>:null}
    <Field aria-label="الكمية المتوفرة" placeholder="الكمية" value={stock} onChangeText={setStock} keyboardType="numeric" disabled={formLocked} />
    <Button disabled={formLocked} selected={available} onPress={()=>setAvailable(v=>!v)}>{available?'العرض متاح عند الإنشاء':'العرض متوقف عند الإنشاء'}</Button>
    {privateAttempt&&!submitting?<Banner tone="warning">لم تتأكد نتيجة إضافة المنتج. أعد المحاولة بالبيانات نفسها.</Banner>:null}
    <Button disabled={!canSubmit} onPress={()=>void submitNew()}>
     {privateAttempt?'إعادة تأكيد إضافة المنتج':'إضافة منتج'}
    </Button>
   </Card>
  </Stack>
 );
}
