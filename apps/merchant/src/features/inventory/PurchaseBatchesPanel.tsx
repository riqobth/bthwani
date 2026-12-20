import {parseIntegerInput,ServiceError,validPurchaseBatchInput,type CatalogItem,type PurchaseBatch,type PurchaseBatchInput,type Supplier} from '@bthwani/api-client';
import {Banner,Body,Button,Card,Field,Stack} from '@bthwani/ui-expo/components';
import {useRef,useState} from 'react';
import {merchantRequestId,supportsMerchantRequestId} from '../request-id';

export type PurchaseBatchActions={
 suppliers:(after?:string)=>Promise<Supplier[]>;
 read:(before?:string)=>Promise<PurchaseBatch[]>;
 recovery:()=>PurchaseBatchInput|'unavailable'|null;
 submit:(input:PurchaseBatchInput)=>Promise<void>;
};
export function PurchaseBatchesPanel({items,actions,busy,onStock}:{items:CatalogItem[];actions:PurchaseBatchActions;busy:boolean;onStock:(id:number)=>void}){
 const [suppliers,setSuppliers]=useState<Supplier[]|null>(null),[supplierId,setSupplierId]=useState('');
 const [rows,setRows]=useState<PurchaseBatch[]|null>(null),[query,setQuery]=useState('');
 const [lines,setLines]=useState<{itemId:number;quantity:number}[]>([]),[quantities,setQuantities]=useState<Record<number,string>>({});
 const [review,setReview]=useState(false),[running,setRunning]=useState(false),[message,setMessage]=useState('');
 const lock=useRef(false), recovery=actions.recovery(), blocked=busy||running||recovery!==null;
 const available=items.filter(i=>!lines.some(l=>l.itemId===i.id)&&i.title.toLocaleLowerCase().includes(query.trim().toLocaleLowerCase())).slice(0,30);
 const supplier=suppliers?.find(s=>s.id===supplierId&&s.active);
 async function loadSuppliers(after?:string){
  try{const page=await actions.suppliers(after);setSuppliers(prev=>after&&prev?[...prev,...page]:page)}
  catch{setMessage('تعذر تحميل الموردين. أعد المحاولة.')}
 }
 async function load(before?:string){
  try{const page=await actions.read(before);setRows(prev=>before&&prev?[...prev,...page]:page)}
  catch{setMessage('تعذر تحميل أوامر الشراء. أعد المحاولة.')}
 }
 async function submit(){
  if(lock.current||busy)return;
  let input:PurchaseBatchInput;
  if(recovery&&recovery!=='unavailable')input=recovery;
  else{
   if(!review||!supplier||!supportsMerchantRequestId())return;
   input={requestId:merchantRequestId(),supplierId:supplier.id,lines};
   if(!validPurchaseBatchInput(input))return;
  }
  lock.current=true;setRunning(true);setReview(false);setMessage('');
  try{
   await actions.submit(input);setLines([]);setQuantities({});setMessage('سُجّل أمر الشراء متعدد الأصناف.');await load();
  }catch(e){
   setMessage(e instanceof ServiceError&&[400,409].includes(e.status)?'لم يُقبل الطلب. حدّث البيانات وراجعها.':'تعذر تأكيد النتيجة. أعد التحقق من الطلب نفسه.');
  }finally{lock.current=false;setRunning(false)}
 }
 return <Card gap="sm" padding="md" testID="purchase-batches">
  <Body emphasis="strong">أوامر الشراء متعددة الأصناف</Body>
  {message?<Banner tone="info" role="status">{message}</Banner>:null}
  {recovery==='unavailable'?<Banner tone="warning" role="alert">تعذر قراءة الطلب المعلق.</Banner>:
   recovery?<Button disabled={busy||running} onPress={()=>void submit()}>إعادة التحقق من دفعة الشراء المعلقة</Button>:null}
  <Button variant="secondary" disabled={busy||running} onPress={()=>void loadSuppliers()}>{suppliers?'تحديث الموردين':'عرض الموردين'}</Button>
  {suppliers?.filter(s=>s.active).map(s=><Button key={s.id} variant={supplierId===s.id?'primary':'ghost'} disabled={blocked}
   onPress={()=>{setSupplierId(s.id);setReview(false)}}>{s.name}</Button>)}
  {suppliers&&suppliers.length>0&&suppliers.length%100===0?<Button variant="ghost" disabled={blocked} onPress={()=>void loadSuppliers(suppliers.at(-1)?.id)}>موردون إضافيون</Button>:null}
  <Field label="البحث عن صنف للشراء" value={query} disabled={blocked} onChangeText={setQuery}/>
  {available.map(i=>{
   const qty=parseIntegerInput(quantities[i.id]??'',1,2147483647);
   return <Stack key={i.id} gap="xs">
    <Body>{i.title} · {i.unit}</Body>
    <Field aria-label={'كمية '+i.title} keyboardType="numeric" value={quantities[i.id]??''} disabled={blocked} onChangeText={v=>setQuantities(p=>({...p,[i.id]:v}))}/>
    <Button variant="secondary" disabled={blocked||qty===null||lines.length>=50} onPress={()=>{
     if(qty===null)return;setLines(p=>[...p,{itemId:i.id,quantity:qty}]);setReview(false);
    }}>إضافة {i.title}</Button>
   </Stack>
  })}
  {lines.map(l=><Stack key={l.itemId} gap="xs">
   <Body>{items.find(i=>i.id===l.itemId)?.title??l.itemId} · {l.quantity}</Body>
   <Button variant="ghost" disabled={blocked} onPress={()=>{setLines(p=>p.filter(x=>x.itemId!==l.itemId));setReview(false)}}>إزالة الصنف</Button>
  </Stack>)}
  {review?<Stack gap="sm">
   <Body>تأكيد شراء {lines.length} أصناف من {supplier?.name}؟</Body>
   <Button disabled={blocked||!supplier||!lines.length} onPress={()=>void submit()}>تأكيد دفعة الشراء</Button>
   <Button variant="ghost" disabled={blocked} onPress={()=>setReview(false)}>رجوع</Button>
  </Stack>:<Button disabled={blocked||!supplier||!lines.length||!supportsMerchantRequestId()} onPress={()=>setReview(true)}>مراجعة دفعة الشراء</Button>}
  <Button variant="secondary" disabled={busy||running} onPress={()=>void load()}>{rows?'تحديث دفعات الشراء':'عرض دفعات الشراء'}</Button>
  {rows?.map(b=><Stack key={b.id} gap="xs">
   <Body emphasis="strong">{b.supplier}</Body>
   {b.lines.map(l=><Stack key={l.orderId} gap="xs">
    <Body>{items.find(i=>i.id===l.itemId)?.title??l.itemId} · استُلم {l.received} من {l.quantity} {l.unit}{l.cancelled?' · أُلغي '+l.cancelled:''}</Body>
    {l.received+l.cancelled<l.quantity&&items.some(i=>i.id===l.itemId)?<Button variant="ghost" disabled={busy||running} onPress={()=>onStock(l.itemId)}>فتح استلام {items.find(i=>i.id===l.itemId)?.title}</Button>:null}
   </Stack>)}
  </Stack>)}
  {rows&&rows.length>0&&rows.length%50===0?<Button variant="ghost" disabled={busy||running} onPress={()=>void load(rows.at(-1)?.id)}>دفعات أقدم</Button>:null}
  {rows&&!rows.length?<Body>لا توجد دفعات شراء بعد.</Body>:null}
 </Card>;
}
