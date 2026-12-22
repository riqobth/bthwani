import {PurchaseReceiptHistoryPanel} from './PurchaseReceiptHistoryPanel';
import {ReplenishmentPanel} from './ReplenishmentPanel';
import type {ReplenishmentEvidence} from '@bthwani/api-client';
import type {LotCountActions} from './LotCountPanel';
import {parseIntegerInput,ServiceError,validPurchaseLotInput,validRejectionInput,type PurchaseDeliveryRejection,validPurchaseOrderInput,validStockReceiptInput,validSupplierInput,type StockLotBalance,type StockLotAdjustmentInput,
 type PurchaseOrderProgress,type PurchaseReceiptHistoryEntry,type PurchaseLot,type StockLocationBalances,type Supplier} from '@bthwani/api-client';
import {Banner,Body,Button,Card,Field,Stack} from '@bthwani/ui-expo/components';
import {useRef,useState} from 'react';
import {merchantRequestId,supportsMerchantRequestId} from '../request-id';
import type {StockLocationActions} from './StockTransferPanel';
import type {PurchaseCommand} from './purchase-order-slot';

function today(){
 const parts=new Intl.DateTimeFormat('en-CA',{timeZone:'Asia/Aden',year:'numeric',month:'2-digit',day:'2-digit'}).formatToParts(new Date());
 return ['year','month','day'].map(t=>parts.find(p=>p.type===t)?.value).join('-');
}
export type PurchaseActions={
 evidence:(itemId:number)=>Promise<ReplenishmentEvidence>;
 lotCounts:LotCountActions;
 read:(itemId:number,before?:string)=>Promise<PurchaseOrderProgress[]>;
 lots:(itemId:number,before?:string)=>Promise<PurchaseLot[]>;
 searchLots:(code:string,before?:string)=>Promise<PurchaseLot[]>;
 lotBalances:(itemId:number,before?:string)=>Promise<StockLotBalance[]>;
 lotRecovery:(itemId:number,root:string)=>StockLotAdjustmentInput|'unavailable'|null;
 adjustLot:(itemId:number,root:string,input:StockLotAdjustmentInput)=>Promise<void>;
 receipts:(itemId:number,orderId:string,before?:string)=>Promise<PurchaseReceiptHistoryEntry[]>;
 rejections:(itemId:number,orderId:string,before?:string)=>Promise<PurchaseDeliveryRejection[]>;
 suppliers:(after?:string)=>Promise<Supplier[]>;
 recovery:(itemId:number,stockId:string)=>PurchaseCommand|'unavailable'|null;
 submit:(command:PurchaseCommand)=>Promise<void>;
};
export function PurchaseOrdersPanel({storeId,itemId,stockId,stockVersion,unit,actions,locations,busy}:{storeId:number;itemId:number;stockId:string;stockVersion?:string;unit:string;actions:PurchaseActions;locations:StockLocationActions;busy:boolean}){
 const [rows,setRows]=useState<PurchaseOrderProgress[]|null>(null),[suppliers,setSuppliers]=useState<Supplier[]|null>(null);
 const [supplierName,setSupplierName]=useState(''),[supplierId,setSupplierId]=useState<string|null>(null);
 const [statusTarget,setStatusTarget]=useState<Supplier|null>(null),[supplierReview,setSupplierReview]=useState(false);
 const [location,setLocation]=useState<StockLocationBalances|null>(null),[branch,setBranch]=useState<string|undefined>();
 const [locationLoading,setLocationLoading]=useState(false);
 const branchName=location?.branches.find(b=>b.id===branch&&b.enabled)?.name;
 const [lotEnabled,setLotEnabled]=useState(false),[lotCode,setLotCode]=useState(''),[expiry,setExpiry]=useState('');
 const [lots,setLots]=useState<PurchaseLot[]|null>(null);
 const [quantity,setQuantity]=useState(''),[reference,setReference]=useState('');
 const [rejecting,setRejecting]=useState(false),[reason,setReason]=useState('');
 const [rejections,setRejections]=useState<{orderId:string;rows:PurchaseDeliveryRejection[]}|null>(null);
 async function loadRejections(orderId:string,before?:string){
  try{const page=await actions.rejections(itemId,orderId,before);
   setRejections(prev=>({orderId,rows:before&&prev?.orderId===orderId?[...prev.rows,...page]:page}));
  }catch{setMessage('تعذر تحميل سجل رفض التسليم. أعد المحاولة.')}
 }
 const [selected,setSelected]=useState<string|null>(null),[review,setReview]=useState(false);
 const [cancelTarget,setCancelTarget]=useState<PurchaseOrderProgress|null>(null);
 const [message,setMessage]=useState(''),[running,setRunning]=useState(false);
 const lock=useRef(false);
 const [adviceVersion,setAdviceVersion]=useState(0);
 const [adviceBasis,setAdviceBasis]=useState<{reviewedStockId:string;reviewedUnitEpoch:string}|null>(null);
 const recovery=actions.recovery(itemId,stockId);
 const order=rows?.find(p=>p.id===selected);
 const supplier=suppliers?.find(s=>s.id===supplierId&&s.active);
 const units=parseIntegerInput(quantity,1,2147483647);
 const blocked=busy||running||recovery!==null;
 const valid=units!==null&&supportsMerchantRequestId()&&(selected?
  !!order&&units<=order.quantity-order.received-order.cancelled&&(rejecting?
   validRejectionInput({requestId:stockId,stockId,quantity:units,reference,reason}):
   validStockReceiptInput({requestId:stockId,stockId,quantity:units,reference,...(branch?{branchId:branch}:{})})&&(!branch||!!branchName)&&
   (!lotEnabled||validPurchaseLotInput({requestId:stockId,stockId,quantity:units,reference,...(branch?{branchId:branch}:{}),lotCode,...(expiry?{expiresOn:expiry}:{})}))):
  !!supplier&&validPurchaseOrderInput({requestId:stockId,supplier:supplier.name,supplierId:supplier.id,quantity:units}));
 async function load(before?:string){
  try{const page=await actions.read(itemId,before);setRows(prev=>before&&prev?[...prev,...page]:page)}
  catch{setMessage('تعذر تحميل أوامر الشراء. أعد المحاولة.')}
 }
 async function loadSuppliers(after?:string){
  try{const page=await actions.suppliers(after);setSuppliers(prev=>after&&prev?[...prev,...page]:page)}
  catch{setMessage('تعذر تحميل الموردين. أعد المحاولة.')}
 }
 async function run(command:PurchaseCommand){
  if(lock.current||busy)return;
  lock.current=true;setRunning(true);setReview(false);setSupplierReview(false);setMessage('');
  try{
   await actions.submit(command);
   setQuantity('');setAdviceBasis(null);setReference('');setSelected(null);setStatusTarget(null);setCancelTarget(null);
   if(command.kind==='supplier'||command.kind==='supplier-status'){
    setSupplierName('');setSupplierId(null);await loadSuppliers();setMessage('تم تحديث الموردين.');
   }else{
    setLotEnabled(false);setLotCode('');setExpiry('');setRejecting(false);setReason('');
    if(command.kind==='reject')await loadRejections(command.orderId);
    setMessage(command.kind==='reject'?'سُجّل رفض التسليم دون إضافة المخزون.':command.kind==='create'?'سُجّل أمر الشراء.':command.kind==='cancel'?'أُلغي المتبقي من أمر الشراء.':'سُجّل استلام أمر الشراء.');await load();
   }
  }catch(error){
   if(error instanceof ServiceError&&error.status===409&&command.kind==='create'&&command.input.reviewedUnitEpoch!==undefined){
    setQuantity('');setAdviceBasis(null);setReview(false);
   }
   setMessage(error instanceof ServiceError&&[400,409].includes(error.status)?
    'لم يُقبل الطلب. حدّث البيانات وراجعها.':'تعذر تأكيد النتيجة. أعد التحقق من الطلب نفسه.');
  }finally{setAdviceVersion(v=>v+1);lock.current=false;setRunning(false)}
 }
 function submit(){
  if(recovery&&recovery!=='unavailable'){void run(recovery);return}
  if(blocked)return;
  const base={storeId,itemId,stockId},requestId=merchantRequestId();
  if(supplierReview&&statusTarget){
   void run({...base,kind:'supplier-status',input:{requestId,supplierId:statusTarget.id,revision:statusTarget.revision,active:!statusTarget.active}});return;
  }
  if(supplierReview&&validSupplierInput({requestId,name:supplierName})){
   void run({...base,kind:'supplier',input:{requestId,name:supplierName}});return;
  }
  if(!review||!valid||units===null)return;
  if(selected&&rejecting)void run({...base,kind:'reject',orderId:selected,input:{requestId,stockId,quantity:units,reference,reason}});
  else if(selected)void run({...base,kind:'receive',orderId:selected,input:{requestId,stockId,quantity:units,reference,...(branch?{branchId:branch}:{})},
   ...(lotEnabled?{lot:{lotCode,...(expiry?{expiresOn:expiry}:{})}}:{})});
  else if(supplier)void run({...base,kind:'create',input:{requestId,supplier:supplier.name,supplierId:supplier.id,quantity:units,...(adviceBasis??{})}});
 }
 async function loadLots(before?:string){
  try{const page=await actions.lots(itemId,before);setLots(p=>before&&p?[...p,...page]:page)}
  catch{setMessage('تعذر تحميل دفعات الاستلام. أعد المحاولة.')}
 }
 async function loadLocations(){
  if(locationLoading)return;
  setLocationLoading(true);
  try{const data=await locations.read(itemId);if(data.stockId!==stockId)throw new Error('Stock changed');setLocation(data)}
  catch{setLocation(null);setBranch(undefined);setMessage('تعذر تحميل مواقع الاستلام. يمكنك الاستلام إلى الرصيد المركزي.')}
  finally{setLocationLoading(false)}
 }
 function choose(id:string|null){setAdviceBasis(null);setRejecting(false);setReason('');setSelected(id);setQuantity('');setReference('');setReview(false);setMessage('');setLotEnabled(false);setLotCode('');setExpiry('');setBranch(undefined);setLocation(null)}
 return <Card gap="sm" padding="md" testID="purchase-orders">
  <Body emphasis="strong">أوامر شراء الصنف</Body>
  <Body>اختر المورد وسجّل الكميات التي تصل إلى الرصيد المركزي على دفعات.</Body>
  <ReplenishmentPanel key={`${String(stockVersion)}:${adviceVersion}`} storeId={storeId} itemId={itemId} stockId={stockId}
   read={actions.evidence} disabled={blocked} canUse={!selected&&!cancelTarget&&!review&&!quantity&&!supplierReview}
   onUse={(v,e)=>{if(!blocked&&!selected&&!cancelTarget&&!review&&!quantity&&!supplierReview&&e.stockId===stockId){setAdviceBasis({reviewedStockId:e.stockId,reviewedUnitEpoch:e.unitEpoch});setQuantity(v);setReview(false)}}}/>
  {message?<Banner tone="info" role="status">{message}</Banner>:null}
  {recovery==='unavailable'?<Banner tone="warning" role="alert">تعذر قراءة الطلب المعلق.</Banner>:
   recovery?<Button disabled={busy||running} onPress={submit}>إعادة التحقق من أمر الشراء المعلق</Button>:null}
  <Button variant="secondary" disabled={busy||running} onPress={()=>loadSuppliers()}>{suppliers?'تحديث الموردين':'عرض الموردين'}</Button>
  {suppliers?.map(s=><Stack key={s.id} gap="xs">
   <Button variant={supplierId===s.id?'primary':'ghost'} disabled={blocked||!s.active} onPress={()=>{setSupplierId(s.id);setReview(false)}}>{s.name}{s.active?'':' · غير نشط'}</Button>
   <Button variant="ghost" aria-label={`${s.active?'تعطيل المورد':'تفعيل المورد'} ${s.name}`} disabled={blocked} onPress={()=>{setStatusTarget(s);setSupplierReview(true)}}>{s.active?'تعطيل المورد':'تفعيل المورد'}</Button>
  </Stack>)}
  {suppliers?.length===100||suppliers&&suppliers.length>100&&suppliers.length%100===0?
   <Button variant="ghost" disabled={blocked} onPress={()=>loadSuppliers(suppliers?.at(-1)?.id)}>موردون إضافيون</Button>:null}
  {!suppliers?<Body>اعرض الموردين لاختيار مورد لأمر جديد.</Body>:<>
   <Field aria-label="اسم المورد الجديد" value={supplierName} disabled={blocked} onChangeText={v=>{setSupplierName(v);setStatusTarget(null);setSupplierReview(false)}}/>
   <Button variant="secondary" disabled={blocked||!supportsMerchantRequestId()||!validSupplierInput({requestId:stockId,name:supplierName})}
    onPress={()=>{setStatusTarget(null);setSupplierReview(true)}}>مراجعة إضافة المورد</Button>
  </>}
  {supplierReview?<Stack gap="sm">
   <Body>{statusTarget?`${statusTarget.active?'تعطيل':'تفعيل'} ${statusTarget.name}`:`إضافة ${supplierName}`}؟</Body>
   <Button disabled={blocked} onPress={submit}>تأكيد المورد</Button>
   <Button variant="ghost" onPress={()=>setSupplierReview(false)}>رجوع</Button>
  </Stack>:null}
  <Button variant="secondary" disabled={busy||running} onPress={()=>load()}>{rows?'تحديث الأوامر':'عرض أوامر الشراء'}</Button>
  {rows?.map(p=><Stack key={p.id} gap="xs">
   <Body>{p.supplier} · استُلم {p.received} من {p.quantity} {p.unit}</Body>
   {p.cancelled>0?<Body>أُلغي المتبقي · {p.cancelled} {p.unit}</Body>:null}
   {p.received+p.cancelled<p.quantity?<>
    <Button variant="secondary" disabled={blocked} onPress={()=>{setCancelTarget(null);choose(p.id)}}>استلام من هذا الأمر</Button>
    <Button variant="ghost" disabled={blocked} onPress={()=>{setCancelTarget(null);choose(p.id);setRejecting(true)}}>تسجيل رفض تسليم</Button>
    <Button variant="ghost" disabled={blocked||!supportsMerchantRequestId()} onPress={()=>{choose(null);setCancelTarget(p);setReview(false)}}>إلغاء المتبقي</Button>
   </>:null}
   <PurchaseReceiptHistoryPanel key={p.id+':'+p.received} orderId={p.id} read={(orderId,before)=>actions.receipts(itemId,orderId,before)} busy={busy||running}/>
   <Button variant="ghost" disabled={busy||running} onPress={()=>void loadRejections(p.id)}>سجل رفض التسليم</Button>
   {rejections?.orderId===p.id?<>
    {rejections.rows.map(r=><Body key={r.requestId}>{r.reference} · {r.quantity} · {r.reason}</Body>)}
    {!rejections.rows.length?<Body>لا توجد عمليات رفض مسجلة.</Body>:null}
    {rejections.rows.length>0&&rejections.rows.length%100===0?<Button variant="ghost" onPress={()=>void loadRejections(p.id,rejections.rows.at(-1)?.requestId)}>سجل أقدم</Button>:null}
   </>:null}
  </Stack>)}
  {cancelTarget?<Stack gap="sm">
   <Body>إلغاء {cancelTarget.quantity-cancelTarget.received-cancelTarget.cancelled} {cancelTarget.unit} المتبقية من أمر {cancelTarget.supplier}؟</Body>
   <Button disabled={blocked||!supportsMerchantRequestId()} onPress={()=>void run({storeId,itemId,stockId,kind:'cancel',orderId:cancelTarget.id,
    input:{requestId:merchantRequestId(),stockId,quantity:cancelTarget.quantity-cancelTarget.received-cancelTarget.cancelled}})}>تأكيد إلغاء المتبقي</Button>
   <Button variant="secondary" disabled={blocked} onPress={()=>setCancelTarget(null)}>رجوع</Button>
  </Stack>:null}
  {rows?.length&&rows.length%100===0?<Button variant="secondary" disabled={busy||running} onPress={()=>load(rows.at(-1)?.id)}>عرض أوامر أقدم</Button>:null}
  {rows&&!rows.length?<Body>لا توجد أوامر شراء لهذا الصنف.</Body>:null}
  {selected?<Body>{rejecting?'رفض تسليم من':'استلام من'} {order?.supplier??'أمر الشراء'}</Body>:<Body>المورد المختار · {supplier?.name??'لم يُحدد'}</Body>}
  <Field aria-label="الكمية" keyboardType="numeric" value={quantity} disabled={blocked} onChangeText={v=>{setQuantity(v);setReview(false)}}/>
  {selected&&!rejecting?<Stack gap="xs">
   <Body>موقع الاستلام · {branchName??'الرصيد المركزي'}</Body>
   <Button variant="ghost" disabled={blocked||locationLoading} onPress={()=>void loadLocations()}>{location?'تحديث مواقع الاستلام':'عرض مواقع الاستلام'}</Button>
   {location?<><Button variant={!branch?'primary':'ghost'} disabled={blocked} onPress={()=>{setBranch(undefined);setReview(false)}}>الرصيد المركزي</Button>
    {location.branches.filter(b=>b.enabled).map(b=><Button key={b.id} variant={branch===b.id?'primary':'ghost'} disabled={blocked}
     onPress={()=>{setBranch(b.id);setReview(false)}}>{b.name}</Button>)}</>:null}
  </Stack>:null}
  {selected?<Field aria-label="مرجع التسليم" value={reference} disabled={blocked} onChangeText={v=>{setReference(v);setReview(false)}}/>:null}
  {selected&&rejecting?<Field aria-label="سبب رفض التسليم" value={reason} maxLength={240} disabled={blocked} onChangeText={v=>{setReason(v);setReview(false)}}/>:null}
  {selected&&!rejecting?<Button variant="ghost" expanded={lotEnabled} disabled={blocked} onPress={()=>{setLotEnabled(v=>!v);setReview(false)}}>تسجيل دفعة وصلاحية اختياري</Button>:null}
  {selected&&!rejecting&&lotEnabled?<>
   <Field aria-label="رمز الدفعة" value={lotCode} maxLength={80} disabled={blocked} onChangeText={v=>{setLotCode(v);setReview(false)}}/>
   <Field aria-label="تاريخ الصلاحية" placeholder="YYYY-MM-DD" value={expiry} maxLength={10} disabled={blocked} onChangeText={v=>{setExpiry(v);setReview(false)}}/>
  </>:null}
  {review?<Stack gap="sm">
   <Body>{selected?(rejecting?'تأكيد رفض':'تأكيد استلام'):'تأكيد شراء'} {units} {selected?order?.unit:unit} · {selected?reference:supplier?.name}{selected&&!rejecting?' · '+(branchName??'الرصيد المركزي'):''}{selected&&rejecting?' · '+reason:''}{selected&&!rejecting&&lotEnabled?' · '+lotCode+' · '+(expiry||'دون صلاحية محددة'):''}؟</Body>
   <Button disabled={blocked||!valid} onPress={submit}>تأكيد</Button>
   <Button variant="secondary" disabled={blocked} onPress={()=>setReview(false)}>رجوع</Button>
  </Stack>:<Button disabled={blocked||!valid} onPress={()=>setReview(true)}>مراجعة {selected?(rejecting?'رفض التسليم':'الاستلام'):'أمر الشراء'}</Button>}
  {selected?<Button variant="secondary" disabled={blocked} onPress={()=>choose(null)}>إنشاء أمر شراء</Button>:null}
  <Button variant="secondary" disabled={busy||running} onPress={()=>void loadLots()}>{lots?'تحديث دفعات الاستلام':'عرض دفعات الاستلام'}</Button>
  {lots?<Body size="caption">تعرض هذه القائمة كميات الاستلام التاريخية.</Body>:null}
  {lots?.map(l=><Body key={l.requestId}>{l.lotCode} · {l.quantity} · {l.expiresOn??'دون صلاحية محددة'} · {l.reference}
   {l.expiresOn&&l.expiresOn<today()?' · انتهت الصلاحية':''}</Body>)}
  {lots&&lots.length>0&&lots.length%100===0?<Button variant="ghost" onPress={()=>void loadLots(lots.at(-1)?.requestId)}>دفعات أقدم</Button>:null}
  {lots&&!lots.length?<Body>لا توجد دفعات مسجلة لهذا الصنف.</Body>:null}
 </Card>;
}
