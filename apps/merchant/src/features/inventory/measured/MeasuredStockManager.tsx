import { parseIntegerInput, ServiceError, validMeasuredStockCommand, validMeasuredPurchaseCommand, type MeasuredPurchaseCommand, type MeasuredStockCommand, type MeasuredStockView, type OwnerVariableOffer } from '@bthwani/api-client';
import { Banner, Body, Button, Field, Stack } from '@bthwani/ui/components';
import { useEffect, useMemo, useRef, useState } from 'react';
import { Platform } from 'react-native';
import { createCommandSlot, nativeCommandEnvironment } from '../../../commands/command-slot';

import { nativeCommandStorage, webCommandStorage } from '../../../commands/command-storage';
import { merchantRequestId, supportsMerchantRequestId } from '../../../commands/request-id';
import type { GTINAccess } from '../../catalog/identity/GTINLookup';
import { ReplenishmentPanel } from '../replenishment/ReplenishmentPanel';
import { ReorderSettings } from '../reorder/ReorderSettings';
import { measuredStockSummary } from './measured-stock-summary';
import {StockLotPanel} from '../lots/StockLotPanel';
import {measuredUnsafeLotActions} from '../lots/measured-unsafe-lot-actions';
import { MeasuredPurchasesPanel } from '../purchases/MeasuredPurchasesPanel';
import { measuredPurchaseSummary, validLocalSupplierCommand, type LocalSupplierCommand } from '../purchases/measured-purchase-command';

type Command=MeasuredStockCommand|MeasuredPurchaseCommand|LocalSupplierCommand;
type Pending={storeId:number;itemId:number;command:Command};
function supplierCommand(v:unknown):v is LocalSupplierCommand{return validLocalSupplierCommand(v)}
type Mode='receive'|'receive_lot'|'transfer'|'count'|'count_lot'|'adjust_lot';
const modes:Record<Mode,string>={
 receive:'استلام رصيد',receive_lot:'استلام دفعة',transfer:'نقل بين المواقع',
 count:'جرد رصيد الموقع',count_lot:'جرد دفعة',adjust_lot:'استبعاد كمية من دفعة',
};
function stockSlot(scope:string|undefined,storeId:number){
 if(!scope||!/^[a-f0-9]{64}$/.test(scope))return null;
 try{
  const environment=Platform.OS==='web'?undefined:nativeCommandEnvironment(process.env.EXPO_PUBLIC_API_URL??'',process.env.EXPO_PUBLIC_IDENTITY_URL??'');
  return createCommandSlot<Pending>({
   prefix:'bthwani.merchant.measured-stock.v1.',scope,entityKey:storeId,environment,
   storage:Platform.OS==='web'?webCommandStorage:nativeCommandStorage,
   validate:(v):v is Pending=>!!v&&typeof v==='object'&&Object.keys(v).length===3&&
    'storeId' in v&&v.storeId===storeId&&'itemId' in v&&typeof v.itemId==='number'&&
    Number.isSafeInteger(v.itemId)&&v.itemId>0&&'command' in v&&
    (validMeasuredStockCommand(v.command)||validMeasuredPurchaseCommand(v.command)||supplierCommand(v.command)),
   requestId:v=>v.command.requestId,
  });
 }catch{return null}
}
// Read before opening an offer so a pending operation can always be recovered after reload.
export function readMeasuredStockPending(access:GTINAccess):number|'unavailable'|null{
 const slot=stockSlot(access.client.context(access.session),access.storeId);
 const p=slot?slot.read():'unavailable';
 return p==='unavailable'?p:p?.itemId??null;
}

export function MeasuredStockManager(props:{
 access:GTINAccess;offer:OwnerVariableOffer;blocked:boolean;focusStock?:string;
 onChanged:()=>Promise<void>;onPendingChange:(pending:boolean)=>void;
}){
 const scope=props.access.client.context(props.access.session)??'unavailable';
 return <MeasuredStockEditor key={`${scope}.${props.access.storeId}.${props.offer.itemId}.${props.focusStock??""}`} {...props}/>;
}

function MeasuredStockEditor({access,offer,blocked,onChanged,onPendingChange,focusStock}:{
 access:GTINAccess;offer:OwnerVariableOffer;blocked:boolean;focusStock?:string;
 onChanged:()=>Promise<void>;onPendingChange:(pending:boolean)=>void;
}){
 const scope=access.client.context(access.session);
 const storeId=access.storeId;
 const slot=useMemo(()=>stockSlot(scope,storeId),[scope,storeId]);
 const [pending,setPending]=useState<Pending|null|'unavailable'>(()=>slot?.read()??(slot?null:'unavailable'));
 const [open,setOpen]=useState(()=>!!pending||!!focusStock);
 const [view,setView]=useState<MeasuredStockView>();
 const [stock,setStock]=useState(focusStock??offer.stockId);
 const [mode,setMode]=useState<Mode>(focusStock?'count':'receive');
 const [branch,setBranch]=useState('');
 const [direction,setDirection]=useState<'to_branch'|'from_branch'>('to_branch');
 const [lot,setLot]=useState<string|null|undefined>();
 const [quantity,setQuantity]=useState('');
 const [reference,setReference]=useState('');
 const [code,setCode]=useState('');
 const [expiry,setExpiry]=useState('');
 const [reason,setReason]=useState('');
 const [adjustReason,setAdjustReason]=useState<'expired'|'damaged'|'count_difference'>('damaged');
 const [review,setReview]=useState(false);
 const [purchases,setPurchases]=useState(false);
 const [purchaseRevision,setPurchaseRevision]=useState(0);
 const [busy,setBusy]=useState(false);
 const [message,setMessage]=useState('');
 const [reload,setReload]=useState(0);
 const lock=useRef(false);
 const generation=useRef(0);
 const callback=useRef(onPendingChange);callback.current=onPendingChange;
 const ownPending=!!pending&&(pending==='unavailable'||pending.itemId===offer.itemId);
 useEffect(()=>{callback.current(ownPending);return ()=>callback.current(false)},[ownPending]);
 // Reload explicitly requests a fresh server projection after a command or manual refresh.
 // biome-ignore lint/correctness/useExhaustiveDependencies: Reload is an intentional refresh trigger.
 useEffect(()=>{
  if(!open||!access.active){setView(undefined);return}
  const n=++generation.current;
  setView(undefined);setReview(false);
  void access.client.measuredStock(access.session,access.storeId,offer.itemId,stock).then(v=>{
   if(generation.current===n){setView(v)}
  },()=>{if(generation.current===n)setMessage('تعذر تحميل أرصدة القياس. أعد تحميل الأرصدة.')});
  return ()=>{generation.current++};
 },[access.client,access.session,access.storeId,access.active,offer.itemId,open,stock,reload]);
 const page=view?.countPage;
 const locations=view?.locations;
 const selectedLot=lot===null?page?.untracked:page?.lots.find(l=>l.lotId===lot);
 const selectedBranch=locations?.branches.find(b=>b.id===branch);
 const units=parseIntegerInput(quantity,mode==='count'||mode==='count_lot'?0:1,2147483647);
 const otherPending=!!pending&&pending!=='unavailable'&&pending.itemId!==offer.itemId;
 const disabled=blocked||busy||!access.active||!!pending||!slot||!supportsMerchantRequestId();
 function changeMode(next:Mode){
  setMode(next);setReview(false);setQuantity('');setReason('');setLot(undefined);setMessage('');
  if((next==='receive'||next==='receive_lot'||next==='transfer')&&stock!==offer.stockId)setStock(offer.stockId);
 }
 function selectStock(id:string){
  setStock(id);setLot(undefined);setQuantity('');setReason('');setReview(false);setMessage('');
 }
 function build(requestId:string):MeasuredStockCommand|null{
  if(!view||!page||units===null)return null;
  const kind=view.locations.kind;
  let cmd:MeasuredStockCommand;
  switch(mode){
   case 'receive':
    if(stock!==offer.stockId)return null;
    cmd={action:'receive',kind,requestId,stockId:stock,quantity:units,reference:reference.trim()};break;
   case 'receive_lot':
    if(stock!==offer.stockId)return null;
    cmd={action:'receive_lot',kind,requestId,stockId:stock,quantity:units,reference:reference.trim(),code:code.trim(),expiresOn:expiry.trim()||null};break;
   case 'transfer':
    if(!selectedBranch||(direction==='to_branch'&&!selectedBranch.enabled)||
     units>(direction==='to_branch'?view.locations.availableQty:selectedBranch.availableQty))return null;
    cmd={action:'transfer',kind,requestId,branchId:branch,direction,quantity:units,revision:view.locations.revision};break;
   case 'count':
    if(page.blocked||page.lots.length||page.next||BigInt(units)<BigInt(page.untracked.held))return null;
    if(page.branchId)cmd={action:'count_branch',kind,requestId,stockId:stock,branchId:page.branchId,
     expectedMovement:page.expectedMovement,physicalQty:units,reason:reason.trim()};
    else cmd={action:'count_central',kind,requestId,stockId:stock,expectedMovement:page.expectedMovement,physicalQty:units,reason:reason.trim()};
    break;
   case 'count_lot':
    if(page.blocked||lot===undefined||!selectedLot||BigInt(units)<BigInt(selectedLot.held))return null;
    cmd={action:'count_lot',kind,requestId,stockId:stock,lotId:lot,expectedMovement:page.expectedMovement,physicalQty:units,reason:reason.trim()};break;
   case 'adjust_lot':
    if(!lot||!selectedLot||units>selectedLot.available)return null;
    cmd={action:'adjust_lot',kind,requestId,stockId:stock,lotId:lot,expectedQuantity:selectedLot.available,quantity:units,reason:adjustReason};break;
  }
  return validMeasuredStockCommand(cmd)?cmd:null;
 }
 const valid=!!(view&&build(view.locations.stockId));
 async function loadMore(){
  if(lock.current||disabled||!page?.next)return;
  const n=++generation.current;lock.current=true;setBusy(true);setReview(false);
  try{
   const more=await access.client.measuredStock(access.session,access.storeId,offer.itemId,stock,page.next);
   if(n!==generation.current)return;
   if(more.countPage.expectedMovement!==page.expectedMovement){setReload(x=>x+1);setLot(undefined);setMessage('تغيّر الرصيد. راجع أساس الجرد الجديد.');return}
   setView({...more,countPage:{...more.countPage,lots:[...page.lots,...more.countPage.lots]}});
  }catch{setMessage('تعذر تحميل الدفعات التالية. أعد المحاولة.')}
  finally{lock.current=false;setBusy(false)}
 }
 async function submit(proposed?:MeasuredPurchaseCommand|LocalSupplierCommand){
  if(lock.current||blocked||!access.active||!slot||pending==='unavailable'||otherPending)return;
  let intent=pending;
  if(!intent){
   if((!proposed&&!review)||!supportsMerchantRequestId())return;
   const command=proposed??build(merchantRequestId());
   if(!command)return;
   intent={storeId:access.storeId,itemId:offer.itemId,command};
   if(!slot.write(intent)){setMessage('تعذر حفظ مرجع العملية للاسترجاع.');return}
   setPending(intent);
  }
  if(intent.itemId!==offer.itemId)return;
  lock.current=true;setBusy(true);setReview(false);setMessage('');
  try{
   const command=intent.command;
   if(supplierCommand(command)){
    if(command.action==='supplier')await access.client.createSupplier(access.session,storeId,{requestId:command.requestId,name:command.name});
    else await access.client.setSupplierActive(access.session,storeId,command.supplierId,command.revision,command.active);
   }
   else if(validMeasuredPurchaseCommand(command))await access.client.commandMeasuredPurchase(access.session,storeId,offer.itemId,command);
   else if(validMeasuredStockCommand(command))await access.client.commandMeasuredStock(access.session,storeId,offer.itemId,command);
   else return;
   slot.remove(intent.command.requestId);setPending(null);setQuantity('');setReference('');setCode('');setExpiry('');setReason('');setLot(undefined);
   setMessage(validMeasuredPurchaseCommand(command)?'تم تسجيل عملية الشراء.':supplierCommand(command)?'تم تسجيل المورد.':'تم تسجيل حركة المخزون.');
   setReload(n=>n+1);setPurchaseRevision(n=>n+1);
   try{await onChanged()}catch{setMessage('تم تسجيل الحركة. تعذر تحديث العرض، أعد تحميله.')}
  }catch(error){
   if(error instanceof ServiceError&&[400,409].includes(error.status)){
    slot.remove(intent.command.requestId);setPending(null);setReload(n=>n+1);setLot(undefined);
    setPurchaseRevision(n=>n+1);setMessage('لم تُقبل العملية. راجع البيانات الحالية قبل محاولة جديدة.');
   }else setMessage('لم تتأكد النتيجة. أعد تأكيد الحركة نفسها بعد استعادة الوصول.');
  }finally{lock.current=false;setBusy(false)}
 }
 function edit(fn:(v:string)=>void,value:string){fn(value);setReview(false)}
 const unit=locations?.baseUnit??offer.baseUnit;
 if(!access.active)return null;
 return <Stack gap="sm" testID={`measured-stock-${offer.itemId}`}>
  <Button variant="secondary" expanded={open} disabled={busy} onPress={()=>setOpen(v=>!v)}>إدارة مخزون القياس</Button>
  {open?<>
   <ReplenishmentPanel key={`advice-${offer.itemId}`} storeId={storeId} itemId={offer.itemId} stockId={offer.stockId}
    disabled={blocked||!!pending} read={id=>access.client.replenishmentEvidence(access.session,storeId,id)}/>
   <StockLotPanel itemId={offer.itemId} root={offer.stockId}
    actions={measuredUnsafeLotActions(access,onChanged)} busy={blocked||!!pending}/>
   {!pending?<ReorderSettings access={access} itemId={offer.itemId} focusStock={focusStock}/>:null}
   {message?<Banner tone="info" role="status">{message}</Banner>:null}
   {pending==='unavailable'?<Banner tone="warning" role="alert">تعذر قراءة مرجع الحركة. استعد سياق الحساب قبل أي تغيير.</Banner>:
    otherPending?<Banner tone="warning" role="alert">توجد حركة معلقة للعرض رقم {pending?pending.itemId:''}. افتح ذلك العرض لاستعادتها.</Banner>:
    pending?<Stack gap="xs">
     <Banner tone="warning">لم تتأكد نتيجة الحركة السابقة. راجع تفاصيلها قبل إعادة تأكيدها.</Banner>
     {(validMeasuredStockCommand(pending.command)?measuredStockSummary(pending.command):measuredPurchaseSummary(pending.command)).map(line=><Body key={line}>{line}</Body>)}
     <Button disabled={blocked||busy} onPress={()=>void submit()}>إعادة تأكيد حركة المخزون نفسها</Button>
    </Stack>:<>
     <Body>الأرصدة والإدخالات بوحدة {unit}. راجع الحركة قبل تأكيدها.</Body>
     {!view?<Body role="status">{message?'الأرصدة غير متاحة':'جارٍ تحميل الأرصدة…'}</Body>:<>
      <Body emphasis="strong">المركزي · متاح {view.locations.availableQty} {unit}</Body>
      {view.locations.branches.map(b=><Body key={b.id}>{b.name} · متاح {b.availableQty} {unit}{b.enabled?'':' · متوقف'}</Body>)}
      <Button variant={purchases?'primary':'secondary'} disabled={disabled} onPress={()=>{setPurchases(v=>!v);setReview(false)}}>أوامر شراء الموردين</Button>
      {purchases?<MeasuredPurchasesPanel access={access} locations={view.locations} revision={purchaseRevision}
       disabled={disabled} submit={command=>void submit(command)}/>:<>
      {Object.entries(modes).map(([key,label])=><Button key={key} variant={mode===key?'primary':'ghost'} disabled={disabled}
       onPress={()=>changeMode(key as Mode)}>{label}</Button>)}
      {mode==='transfer'?<>
       <Body>اختر الفرع واتجاه النقل.</Body>
       {view.locations.branches.map(b=><Button key={b.id} variant={branch===b.id?'primary':'ghost'} disabled={disabled}
        onPress={()=>{setBranch(b.id);setReview(false)}}>{b.name}</Button>)}
       {(['to_branch','from_branch'] as const).map(d=><Button key={d} variant={direction===d?'primary':'ghost'} disabled={disabled}
        onPress={()=>{setDirection(d);setReview(false)}}>{d==='to_branch'?'إلى الفرع':'من الفرع'}</Button>)}
      </>:null}
      {mode==='count'||mode==='count_lot'||mode==='adjust_lot'?<>
       <Body>اختر موقع المخزون.</Body>
       <Button variant={stock===offer.stockId?'primary':'ghost'} disabled={disabled} onPress={()=>selectStock(offer.stockId)}>المركزي</Button>
       {view.locations.branches.map(b=>{
        const basis=b.countBasis;
        return basis?<Button key={b.id} variant={stock===basis.stockId?'primary':'ghost'}
         disabled={disabled} onPress={()=>selectStock(basis.stockId)}>{b.name}</Button>:null;
       })}
       {page?.blocked&&(mode==='count'||mode==='count_lot')?<Banner tone="warning">توجد بضاعة في حيازة التوصيل. أكمل التسليم قبل الجرد.</Banner>:null}
       {mode==='count'&&page?.lots.length?<Banner tone="info">هذا الموقع يتتبع الدفعات. استخدم جرد الدفعة لتسوية الرصيد.</Banner>:null}
       {mode==='count_lot'||mode==='adjust_lot'?<>
        {mode==='count_lot'&&page?<Button variant={lot===null?'primary':'ghost'} disabled={disabled} onPress={()=>{setLot(null);setReview(false)}}>غير متتبع · {page.untracked.available} {unit}</Button>:null}
        {page?.lots.map(l=><Button key={l.lotId} variant={lot===l.lotId?'primary':'ghost'} disabled={disabled}
         onPress={()=>{setLot(l.lotId);setReview(false)}}>{l.code} · {l.expiresOn??'دون صلاحية'} · متاح {l.available} {unit}</Button>)}
        {page?.next?<Button variant="ghost" disabled={disabled} onPress={()=>void loadMore()}>تحميل دفعات إضافية</Button>:null}
       </>:null}
      </>:null}
      <Field aria-label="الكمية بوحدة القياس الأساسية" label={`الكمية الفعلية ${unit}`} keyboardType="numeric" value={quantity}
       disabled={disabled} onChangeText={v=>edit(setQuantity,v)}/>
      {mode==='receive'||mode==='receive_lot'?<Field label="مرجع التسليم" value={reference} disabled={disabled} onChangeText={v=>edit(setReference,v)}/>:null}
      {mode==='receive_lot'?<>
       <Field label="رمز الدفعة" value={code} disabled={disabled} onChangeText={v=>edit(setCode,v)}/>
       <Field label="تاريخ الصلاحية اختياري YYYY-MM-DD" value={expiry} disabled={disabled} onChangeText={v=>edit(setExpiry,v)}/>
      </>:null}
      {mode==='count'||mode==='count_lot'?<Field label="سبب الجرد أو الفرق" value={reason} disabled={disabled} onChangeText={v=>edit(setReason,v)}/>:null}
      {mode==='adjust_lot'?(['damaged','expired','count_difference'] as const).map(r=><Button key={r} variant={adjustReason===r?'primary':'ghost'}
       disabled={disabled} onPress={()=>{setAdjustReason(r);setReview(false)}}>{{damaged:'تلف',expired:'انتهاء الصلاحية',count_difference:'فرق الجرد'}[r]}</Button>):null}
      {review?<Stack gap="sm">
       <Body>مراجعة {modes[mode]} · {units} {unit}{mode==='transfer'?` · ${selectedBranch?.name??''}`:''}</Body>
       <Body>{mode==='count'||mode==='count_lot'?reason.trim():mode==='receive'||mode==='receive_lot'?reference.trim():mode==='adjust_lot'?{damaged:'تلف',expired:'انتهاء الصلاحية',count_difference:'فرق الجرد'}[adjustReason]:direction==='to_branch'?'إلى الفرع':'من الفرع'}</Body>
       {mode==='receive_lot'?<Body>{code.trim()} · {expiry.trim()||'دون صلاحية'}</Body>:null}
       <Button disabled={disabled||!valid} onPress={()=>void submit()}>تأكيد حركة المخزون</Button>
       <Button variant="ghost" disabled={busy} onPress={()=>setReview(false)}>رجوع</Button>
      </Stack>:<Button disabled={disabled||!valid} onPress={()=>setReview(true)}>مراجعة حركة المخزون</Button>}
      </>}
     </>}
    </>}
   {!pending?<Button variant="secondary" disabled={blocked||busy} onPress={()=>{setMessage('');setReload(n=>n+1)}}>تحديث الأرصدة</Button>:null}
  </>:null}
 </Stack>;
}
