import type { CatalogItem, UpdateCatalogItemInput } from '@bthwani/api-client';
import { formatMoney } from '@bthwani/api-client';
import Feather from '@expo/vector-icons/Feather';
import { Badge, Banner, Body, Button, Card, EmptyState, Field, ItemTitle, Row, SectionTitle, Stack } from '@bthwani/ui/components';
import { useDesignTheme } from '@bthwani/ui/theme';
import { useEffect, useMemo, useRef, useState } from 'react';
import { View, useWindowDimensions } from 'react-native';
import { catalogPage, catalogPageSize, catalogNeedingStockReview, catalogStatusCounts, filterCatalog, filterCatalogByStatus, orderCatalog, stockReviewCounts, type CatalogOrder, type CatalogStatusFilter, type StockReviewFilter, type CatalogStockRequest } from './catalog-list';
import { CatalogExportPanel } from './imports/CatalogExportPanel';
import { CatalogImportPanel } from './imports/CatalogImportPanel';
import { BundleAvailabilityPreview } from './bundles/BundleAvailabilityPreview';
import { StockDetailPanel } from '../inventory/StockDetailPanel';
import type { ReadStockHistory, StockInspection, ShipmentActions, PurchaseBatchActions, PurchaseActions, StockLocationActions, StockCountActions, StockReceivingActions } from '../inventory/contracts';

import { PurchaseBatchesPanel } from '../inventory/purchases/PurchaseBatchesPanel';

import { PurchaseLotSearch } from '../inventory/purchases/PurchaseLotSearch';

import { GTINLookup, type GTINAccess } from './identity/GTINLookup';
import { BarcodeLabel } from './identity/BarcodeLabel';
import { OfferEditForm, type OfferUpdateOutcome } from './offers/OfferEditForm';
import { CataloguePicker } from './identity/CataloguePicker';
import { MeasuredOfferManager } from './offers/MeasuredOfferManager';

type Props = {
 items: CatalogItem[];
 gtinAccess:GTINAccess;
 busy: boolean;
 creationBlocked: boolean;
 detail: StockInspection|null;
 onCatalogueChanged: ()=>Promise<void>;
 onStock: (itemId:number)=>void;
 stockRequest:CatalogStockRequest|null;
 active:boolean;
 onStockRequestHandled:()=>void;
 onCloseStock: ()=>void;
 stockHistory: ReadStockHistory;
 stockLocations: StockLocationActions;
 stockCounts: StockCountActions;
 stockReceiving: StockReceivingActions;
 purchases:PurchaseActions;
 purchaseBatches:PurchaseBatchActions;
 shipments:ShipmentActions;
 onUpdate: (itemId: number, input: UpdateCatalogItemInput) => Promise<OfferUpdateOutcome>;
};

export function CatalogPanel({ items, gtinAccess, busy, creationBlocked, detail, onStock, stockRequest, active, onStockRequestHandled, onCloseStock, stockHistory, stockLocations, stockCounts, stockReceiving, purchases, purchaseBatches, shipments, onUpdate, onCatalogueChanged }: Props) {
 const theme=useDesignTheme();
 const [editingId,setEditingId]=useState<number|null>(null);
 const [actionsId,setActionsId]=useState<number|null>(null);
 const [catalogueOpen,setCatalogueOpen]=useState(false);
 const [catalogueImagePending,setCatalogueImagePending]=useState(false);
 const [measuredPending,setMeasuredPending]=useState(false);
 const [query,setQuery]=useState('');
 const [stockReview,setStockReview]=useState<StockReviewFilter|null>(null);
 const [statusFilter,setStatusFilter]=useState<CatalogStatusFilter>('all');
 const [bundleOpen,setBundleOpen]=useState(false);
 const [batchesOpen,setBatchesOpen]=useState(false);
 const [lotSearchOpen,setLotSearchOpen]=useState(false);
 const [lookupOpen,setLookupOpen]=useState(false);
 const [toolsOpen,setToolsOpen]=useState(false);
 const [page,setPage]=useState(0);
 const [order,setOrder]=useState<CatalogOrder>('original');
 const [orderOpen,setOrderOpen]=useState(false);
 const wideGrid=useWindowDimensions().width>=960;
 const activeItem=editingId;
 const listLocked=activeItem!==null||catalogueImagePending;
 const [stockRequestMissing,setStockRequestMissing]=useState(false);
 const handledStockRequest=useRef<CatalogStockRequest|null>(null);
 const [focus,setFocus]=useState<{itemId:number;stockId:string}>();
 const ordered=useMemo(()=>orderCatalog(items,order),[items,order]);
 const needsStock=useMemo(()=>catalogNeedingStockReview(items),[items]);
 const statusCounts=useMemo(()=>catalogStatusCounts(items),[items]);
 const stockCountsByKind=useMemo(()=>stockReviewCounts(items),[items]);
 const filtered=useMemo(()=>filterCatalog(
  filterCatalogByStatus(stockReview?catalogNeedingStockReview(ordered,stockReview):ordered,statusFilter),
  query
 ),[ordered,query,stockReview,statusFilter]);
 const visible=catalogPage(filtered,page,activeItem);
 useEffect(()=>{
  if(stockRequest===null){handledStockRequest.current=null;return}
  if(!active||busy||listLocked||handledStockRequest.current===stockRequest)return;
  if(typeof stockRequest==='object'&&stockRequest.measured)return;
  handledStockRequest.current=stockRequest;
  if(typeof stockRequest==='string'){
   setStockRequestMissing(false);setQuery('');setStatusFilter('all');setStockReview(stockRequest);setPage(0);setActionsId(null);
   onCloseStock();onStockRequestHandled();return;
  }
  const itemId=typeof stockRequest==='object'?stockRequest.itemId:stockRequest;
  if(!items.some(item=>item.id===itemId)){
   setStockRequestMissing(true);onStockRequestHandled();return;
  }
  setStockRequestMissing(false);setQuery('');setStatusFilter('all');setStockReview(null);setActionsId(null);
  setFocus(typeof stockRequest==='object'?{itemId,stockId:stockRequest.stockId}:undefined);
  setPage(Math.max(0,Math.floor(ordered.findIndex(item=>item.id===itemId)/catalogPageSize)));
  onStock(itemId);onStockRequestHandled();
 },[active,stockRequest,busy,listLocked,items,ordered,onStock,onCloseStock,onStockRequestHandled]);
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
  setQuery('');setStockReview(null);setActionsId(null);
  setPage(Math.max(0,Math.floor(ordered.findIndex(item=>item.id===id)/catalogPageSize)));
  onStock(id);
 }
 const formLocked=busy||creationBlocked||measuredPending||catalogueImagePending;

 return (
  <Stack gap="md">
   <SectionTitle>عروض المتجر والمخزون</SectionTitle>
   {active&&stockRequest!==null&&listLocked?<Body role="status" color="warning">أغلق محرر الصنف الحالي لعرض المخزون المطلوب.</Body>:null}
   {active&&stockRequestMissing?<Body role="status" color="warning">الصنف السابق غير موجود في الكتالوج الحالي.</Body>:null}
   <Stack gap="sm">
    <Field label="البحث في الكتالوج" aria-label="البحث في الكتالوج" placeholder="ابحث بالاسم أو الوحدة أو العملة" value={query} onChangeText={search} disabled={listLocked}/>
    {query?<Button variant="ghost" disabled={listLocked} onPress={()=>search('')}>مسح البحث</Button>:null}
    <Row testID="catalog-status-filters" gap="xs" flexWrap="wrap">
     <Button compact selected={statusFilter==='all'&&stockReview===null} disabled={listLocked}
      variant={statusFilter==='all'&&stockReview===null?'tonal':'secondary'}
      onPress={()=>{setStatusFilter('all');setStockReview(null);setPage(0);setActionsId(null);onCloseStock()}}>
      {`الكل (${statusCounts.all})`}
     </Button>
     <Button compact selected={statusFilter==='active'&&stockReview===null} disabled={listLocked}
      variant={statusFilter==='active'&&stockReview===null?'tonal':'secondary'}
      onPress={()=>{setStatusFilter('active');setStockReview(null);setPage(0);setActionsId(null);onCloseStock()}}>
      {`مفعل (${statusCounts.active})`}
     </Button>
     <Button compact selected={statusFilter==='inactive'&&stockReview===null} disabled={listLocked}
      variant={statusFilter==='inactive'&&stockReview===null?'tonal':'secondary'}
      onPress={()=>{setStatusFilter('inactive');setStockReview(null);setPage(0);setActionsId(null);onCloseStock()}}>
      {`غير مفعل (${statusCounts.inactive})`}
     </Button>
     <Button compact selected={stockReview==='empty'} disabled={listLocked}
      variant={stockReview==='empty'?'tonal':'secondary'}
      onPress={()=>{setStatusFilter('all');setStockReview(v=>v==='empty'?null:'empty');setPage(0);setActionsId(null);onCloseStock()}}>
      {`نفد المخزون (${stockCountsByKind.empty})`}
     </Button>
    </Row>
    <Body role="status">{filtered.length} من {items.length} صنف</Body>
    {listLocked?<Body>أغلق محرر الصنف لتغيير البحث أو الصفحة.</Body>:null}
   </Stack>
   <Row alignItems="center" gap="xs" flexWrap="wrap">
    <Button compact variant={stockReview?'tonal':'secondary'} selected={stockReview!==null} disabled={listLocked}
     onPress={()=>{setStockReview(v=>v?null:'all');setPage(0);setActionsId(null);onCloseStock()}}>
     {stockReview?'عرض الكل':`إشارات المخزون (${needsStock.length})`}
    </Button>
    <Button compact variant="secondary" expanded={orderOpen} onPress={()=>setOrderOpen(v=>!v)}>ترتيب</Button>
    <Button compact variant={toolsOpen?'tonal':'secondary'} expanded={toolsOpen} onPress={()=>setToolsOpen(v=>!v)}>
     {toolsOpen?'إخفاء الأدوات':'أدوات المخزون'}
    </Button>
    {order!=='original'?<Badge tone="accent">
     {{original:'الترتيب الأصلي',name:'حسب الاسم',quantity:'الأقل مخزونًا أولًا'}[order]}
    </Badge>:null}
   </Row>
   {orderOpen?<Row gap="xs" flexWrap="wrap">
    {([['original','الترتيب الأصلي'],['name','حسب الاسم'],['quantity','الأقل مخزونًا أولًا']] as const).map(([value,label])=>
     <Button key={value} compact selected={order===value} disabled={listLocked} variant={order===value?'tonal':'ghost'}
      onPress={()=>{setOrder(value);setPage(0);setActionsId(null);onCloseStock();setOrderOpen(false)}}>{label}</Button>)}
   </Row>:null}
   {toolsOpen?<Row gap="xs" flexWrap="wrap">
    <Button compact variant={bundleOpen?'tonal':'secondary'} expanded={bundleOpen} onPress={()=>setBundleOpen(v=>!v)}>معاينة توفر الحزمة</Button>
    <Button compact variant={batchesOpen?'tonal':'secondary'} expanded={batchesOpen} onPress={()=>setBatchesOpen(v=>!v)}>أوامر الشراء</Button>
    <Button compact variant={lotSearchOpen?'tonal':'secondary'} expanded={lotSearchOpen} onPress={()=>setLotSearchOpen(v=>!v)}>استلامات الدفعات</Button>
    <Button compact variant={lookupOpen?'tonal':'secondary'} expanded={lookupOpen} onPress={()=>setLookupOpen(v=>!v)}>بحث الباركود</Button>
   </Row>:null}
   {stockReview?<Body role="status" color="muted">
    {{all:'كل إشارات المخزون',empty:'الأصناف النافدة',low:'الأصناف منخفضة المخزون'}[stockReview]}
   </Body>:null}
   {bundleOpen&&gtinAccess.active?<BundleAvailabilityPreview key={`${gtinAccess.storeId}:${gtinAccess.client.context(gtinAccess.session)}`} items={items} access={gtinAccess} onChanged={onCatalogueChanged}/>:null}
   {batchesOpen&&gtinAccess.active?<PurchaseBatchesPanel items={items} actions={purchaseBatches} busy={busy} onStock={revealStock}/>:null}
   {lotSearchOpen&&gtinAccess.active?<PurchaseLotSearch key={`${gtinAccess.storeId}:${gtinAccess.client.context(gtinAccess.session)}`} items={items}
    search={purchases.searchLots} onStock={revealStock} disabled={busy||listLocked}/>:null}
   {lookupOpen?<GTINLookup access={gtinAccess} items={items} onStock={revealStock} canOpenStock={!listLocked}/>:null}
   {creationBlocked?<Banner tone="warning">توجد محاولة إنشاء غير مؤكدة في سياق آخر، أو لم يتم تأكيد سياق الحساب. حدّث المتاجر وارجع إلى المتجر المعني قبل إنشاء عرض جديد.</Banner>:null}
   {items.length === 0 ? (
    <EmptyState icon={<Feather name="box" size={24} color={theme.accent}/>} title="لا توجد أصناف في هذا المتجر بعد."/>
   ) : filtered.length===0?(
    <EmptyState icon={<Feather name="search" size={24} color={theme.accent}/>} role="status" title="لا توجد نتائج مطابقة للبحث."
     action={query?<Button variant="ghost" disabled={listLocked} onPress={()=>search('')}>مسح البحث</Button>:undefined}/>
   ) : (
    <View style={{flexDirection:wideGrid?'row':'column',flexWrap:'wrap',gap:12}}>
    {visible.items.map(item => {
     const expanded=editingId===item.id||detail?.itemId===item.id||actionsId===item.id;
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
      <Stack flexDirection="row" flexWrap="wrap" gap="xs">
       {editingId!==item.id?<Button compact variant="tonal" aria-label={`تحرير العرض — ${item.title}`} disabled={busy||listLocked} onPress={()=>setEditingId(item.id)}>تحرير</Button>:null}
       <Button compact variant="secondary" aria-label={`عرض المخزون — ${item.title}`} disabled={busy||catalogueImagePending} onPress={()=>{setFocus(undefined);onStock(item.id)}}>المخزون</Button>
       <Button compact variant="secondary" aria-label={`إجراءات إضافية — ${item.title}`} disabled={catalogueImagePending} expanded={actionsId===item.id} onPress={()=>setActionsId(current=>current===item.id?null:item.id)}>المزيد</Button>
      </Stack>
      {detail?.itemId===item.id?<StockDetailPanel access={gtinAccess} focusStock={focus?.itemId===item.id?focus.stockId:undefined} result={detail.result} busy={busy} onReload={()=>onStock(item.id)} onClose={onCloseStock} history={stockHistory} locations={stockLocations} counts={stockCounts} receiving={stockReceiving} purchases={purchases} shipments={shipments}/>:null}
      {editingId===item.id?<OfferEditForm item={item} access={gtinAccess} busy={busy} onSave={onUpdate} onClose={()=>setEditingId(null)}/>:null}
      {actionsId===item.id?<Stack flexDirection="row" flexWrap="wrap" gap="sm">
       <Button
        disabled={busy||editingId===item.id}
        onPress={() =>
         onUpdate(item.id, {
          priceMinor: item.priceMinor,
          currency: item.currency,
          available: !item.available,
          revision: item.revision
         })
        }
       >
        {item.available ? 'إيقاف' : 'تفعيل'}
       </Button>
      </Stack>:null}
      {actionsId===item.id?<BarcodeLabel key={`${gtinAccess.storeId}:${item.id}`} item={item} access={gtinAccess}/>:null}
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
   {toolsOpen?<>
    <CatalogExportPanel access={gtinAccess} busy={busy}/>
    <CatalogImportPanel key={gtinAccess.storeId+':'+gtinAccess.client.context(gtinAccess.session)} access={gtinAccess}
     items={items} busy={formLocked||listLocked} onChanged={onCatalogueChanged} onEdit={id=>{
      if(listLocked)return;
      setQuery('');setStockReview(null);setActionsId(null);onCloseStock();
      setPage(Math.max(0,Math.floor(ordered.findIndex(item=>item.id===id)/catalogPageSize)));setEditingId(id);
     }}/>
    {gtinAccess.active?<MeasuredOfferManager key={'measured:'+gtinAccess.storeId+':'+gtinAccess.client.context(gtinAccess.session)}
     access={gtinAccess} reorderRequest={stockRequest!==null&&typeof stockRequest==='object'&&stockRequest.measured?stockRequest:null} onReorderHandled={onStockRequestHandled} blocked={busy||creationBlocked||listLocked||catalogueOpen}
     onPendingChange={setMeasuredPending} onChanged={onCatalogueChanged}/>:null}
   </>:null}
   <Card gap="sm">
    <ItemTitle>إضافة عرض من الكتالوج</ItemTitle>
    <Body>اختر منتجًا من كتالوج المشغّل وحدد سعره ومخزونه في متجرك.</Body>
    {<Button variant="secondary" expanded={catalogueOpen} disabled={formLocked}
     onPress={()=>setCatalogueOpen(v=>!v)}>إضافة من الكتالوج</Button>}
    {catalogueOpen&&gtinAccess.active?<CataloguePicker key={gtinAccess.storeId+':'+gtinAccess.client.context(gtinAccess.session)} access={gtinAccess} blocked={busy||creationBlocked||measuredPending} onImagePendingChange={setCatalogueImagePending}
     onChanged={async()=>{await onCatalogueChanged();setCatalogueOpen(false)}}/>:null}
   </Card>
  </Stack>
 );
}
