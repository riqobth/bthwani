import {parseIntegerInput,ServiceError,validPurchaseOrderInput,validStockReceiptInput,validSupplierInput,
 type PurchaseOrderProgress,type Supplier} from '@bthwani/api-client';
import {Banner,Body,Button,Card,Field,Stack} from '@bthwani/ui-expo/components';
import {useRef,useState} from 'react';
import {merchantRequestId,supportsMerchantRequestId} from '../request-id';
import type {PurchaseCommand} from './purchase-order-slot';

export type PurchaseActions={
 read:(itemId:number,before?:string)=>Promise<PurchaseOrderProgress[]>;
 suppliers:(after?:string)=>Promise<Supplier[]>;
 recovery:(itemId:number,stockId:string)=>PurchaseCommand|'unavailable'|null;
 submit:(command:PurchaseCommand)=>Promise<void>;
};
export function PurchaseOrdersPanel({storeId,itemId,stockId,unit,actions,busy}:{storeId:number;itemId:number;stockId:string;unit:string;actions:PurchaseActions;busy:boolean}){
 const [rows,setRows]=useState<PurchaseOrderProgress[]|null>(null),[suppliers,setSuppliers]=useState<Supplier[]|null>(null);
 const [supplierName,setSupplierName]=useState(''),[supplierId,setSupplierId]=useState<string|null>(null);
 const [statusTarget,setStatusTarget]=useState<Supplier|null>(null),[supplierReview,setSupplierReview]=useState(false);
 const [quantity,setQuantity]=useState(''),[reference,setReference]=useState('');
 const [selected,setSelected]=useState<string|null>(null),[review,setReview]=useState(false);
 const [message,setMessage]=useState(''),[running,setRunning]=useState(false);
 const lock=useRef(false);
 const recovery=actions.recovery(itemId,stockId);
 const order=rows?.find(p=>p.id===selected);
 const supplier=suppliers?.find(s=>s.id===supplierId&&s.active);
 const units=parseIntegerInput(quantity,1,2147483647);
 const blocked=busy||running||recovery!==null;
 const valid=units!==null&&supportsMerchantRequestId()&&(selected?
  !!order&&units<=order.quantity-order.received&&validStockReceiptInput({requestId:stockId,stockId,quantity:units,reference}):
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
   setQuantity('');setReference('');setSelected(null);setStatusTarget(null);
   if(command.kind==='supplier'||command.kind==='supplier-status'){
    setSupplierName('');setSupplierId(null);await loadSuppliers();setMessage('تم تحديث الموردين.');
   }else{
    setMessage(command.kind==='create'?'سُجّل أمر الشراء.':'سُجّل استلام أمر الشراء.');await load();
   }
  }catch(error){
   setMessage(error instanceof ServiceError&&[400,409].includes(error.status)?
    'لم يُقبل الطلب. حدّث البيانات وراجعها.':'تعذر تأكيد النتيجة. أعد التحقق من الطلب نفسه.');
  }finally{lock.current=false;setRunning(false)}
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
  if(selected)void run({...base,kind:'receive',orderId:selected,input:{requestId,stockId,quantity:units,reference}});
  else if(supplier)void run({...base,kind:'create',input:{requestId,supplier:supplier.name,supplierId:supplier.id,quantity:units}});
 }
 function choose(id:string|null){setSelected(id);setQuantity('');setReference('');setReview(false);setMessage('')}
 return <Card gap="sm" padding="md" testID="purchase-orders">
  <Body emphasis="strong">أوامر شراء الصنف</Body>
  <Body>اختر المورد وسجّل الكميات التي تصل إلى الرصيد المركزي على دفعات.</Body>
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
   {p.received<p.quantity?<Button variant="secondary" disabled={blocked} onPress={()=>choose(p.id)}>استلام من هذا الأمر</Button>:null}
  </Stack>)}
  {rows?.length&&rows.length%100===0?<Button variant="secondary" disabled={busy||running} onPress={()=>load(rows.at(-1)?.id)}>عرض أوامر أقدم</Button>:null}
  {rows&&!rows.length?<Body>لا توجد أوامر شراء لهذا الصنف.</Body>:null}
  {selected?<Body>استلام من {order?.supplier??'أمر الشراء'}</Body>:<Body>المورد المختار · {supplier?.name??'لم يُحدد'}</Body>}
  <Field aria-label="الكمية" keyboardType="numeric" value={quantity} disabled={blocked} onChangeText={v=>{setQuantity(v);setReview(false)}}/>
  {selected?<Field aria-label="مرجع التسليم" value={reference} disabled={blocked} onChangeText={v=>{setReference(v);setReview(false)}}/>:null}
  {review?<Stack gap="sm">
   <Body>{selected?'تأكيد استلام':'تأكيد شراء'} {units} {selected?order?.unit:unit} · {selected?reference:supplier?.name}؟</Body>
   <Button disabled={blocked||!valid} onPress={submit}>تأكيد</Button>
   <Button variant="secondary" disabled={blocked} onPress={()=>setReview(false)}>رجوع</Button>
  </Stack>:<Button disabled={blocked||!valid} onPress={()=>setReview(true)}>مراجعة {selected?'الاستلام':'أمر الشراء'}</Button>}
  {selected?<Button variant="secondary" disabled={blocked} onPress={()=>choose(null)}>إنشاء أمر شراء</Button>:null}
 </Card>;
}
