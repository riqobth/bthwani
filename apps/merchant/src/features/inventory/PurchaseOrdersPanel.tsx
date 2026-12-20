import {parseIntegerInput,ServiceError,validPurchaseOrderInput,validStockReceiptInput,type PurchaseOrderProgress} from '@bthwani/api-client';
import {Banner,Body,Button,Card,Field,Stack} from '@bthwani/ui-expo/components';
import {useRef,useState} from 'react';
import {merchantRequestId,supportsMerchantRequestId} from '../request-id';
import type {PurchaseCommand} from './purchase-order-slot';

export type PurchaseActions={
 read:(itemId:number,before?:string)=>Promise<PurchaseOrderProgress[]>;
 recovery:(itemId:number,stockId:string)=>PurchaseCommand|'unavailable'|null;
 submit:(command:PurchaseCommand)=>Promise<void>;
};
export function PurchaseOrdersPanel({storeId,itemId,stockId,unit,actions,busy}:{storeId:number;itemId:number;stockId:string;unit:string;actions:PurchaseActions;busy:boolean}){
 const [rows,setRows]=useState<PurchaseOrderProgress[]|null>(null);
 const [supplier,setSupplier]=useState(''),[quantity,setQuantity]=useState(''),[reference,setReference]=useState('');
 const [selected,setSelected]=useState<string|null>(null),[review,setReview]=useState(false);
 const [message,setMessage]=useState(''),[running,setRunning]=useState(false);
 const lock=useRef(false);
 const recovery=actions.recovery(itemId,stockId);
 const order=rows?.find(p=>p.id===selected);
 const units=parseIntegerInput(quantity,1,2147483647);
 const blocked=busy||running||recovery!==null;
 const valid=units!==null&&supportsMerchantRequestId()&&(selected?
  !!order&&units<=order.quantity-order.received&&validStockReceiptInput({requestId:stockId,stockId,quantity:units,reference}):
  validPurchaseOrderInput({requestId:stockId,supplier,quantity:units}));
 async function load(before?:string){
  try{
   const page=await actions.read(itemId,before);
   setRows(previous=>before&&previous?[...previous,...page]:page);
  }
  catch{setMessage('تعذر تحميل أوامر الشراء. أعد المحاولة.')}
 }
 async function submit(){
  if(lock.current||busy||recovery==='unavailable')return;
  let command=typeof recovery==='object'&&recovery?recovery:null;
  if(!command&&review&&valid&&units!==null){
   const requestId=merchantRequestId();
   command=selected?{kind:'receive',storeId,itemId,stockId,orderId:selected,input:{requestId,stockId,quantity:units,reference}}:
    {kind:'create',storeId,itemId,stockId,input:{requestId,supplier,quantity:units}};
  }
  if(!command)return;
  lock.current=true;setRunning(true);setReview(false);setMessage('');
  try{
   await actions.submit(command);
   setQuantity('');setReference('');setSupplier('');setSelected(null);
   setMessage(command.kind==='create'?'سُجّل أمر الشراء.':'سُجّل استلام أمر الشراء.');
   await load();
  }catch(error){
   setMessage(error instanceof ServiceError&&[400,409].includes(error.status)?
    'لم يُقبل الطلب. حدّث الأوامر وراجع البيانات.':'تعذر تأكيد النتيجة. أعد التحقق من الطلب نفسه.');
  }finally{lock.current=false;setRunning(false)}
 }
 function choose(id:string|null){setSelected(id);setQuantity('');setReference('');setReview(false);setMessage('')}
 return <Card gap="sm" padding="md" testID="purchase-orders">
  <Body emphasis="strong">أوامر شراء الصنف</Body>
  <Body>أنشئ أمرًا للمورد لهذا الصنف، وسجّل الكميات التي تصل إلى الرصيد المركزي على دفعات.</Body>
  {message?<Banner tone="info" role="status">{message}</Banner>:null}
  {recovery==='unavailable'?<Banner tone="warning" role="alert">تعذر قراءة الطلب المعلق.</Banner>:
   recovery?<Button disabled={busy||running} onPress={submit}>إعادة التحقق من أمر الشراء المعلق</Button>:null}
  <Button variant="secondary" disabled={busy||running} onPress={()=>load()}>{rows?'تحديث الأوامر':'عرض أوامر الشراء'}</Button>
  {rows?.map(p=><Stack key={p.id} gap="xs">
   <Body>{p.supplier} · استُلم {p.received} من {p.quantity} {p.unit}</Body>
   {p.received<p.quantity?<Button variant="secondary" disabled={blocked} onPress={()=>choose(p.id)}>استلام من هذا الأمر</Button>:null}
  </Stack>)}
  {rows?.length&&rows.length%100===0?<Button variant="secondary" disabled={busy||running} onPress={()=>load(rows.at(-1)?.id)}>عرض أوامر أقدم</Button>:null}
  {rows&&!rows.length?<Body>لا توجد أوامر شراء لهذا الصنف.</Body>:null}
  {selected?<Body>استلام من {order?.supplier??'أمر الشراء'}</Body>:<Field aria-label="اسم المورد" value={supplier} disabled={blocked} onChangeText={v=>{setSupplier(v);setReview(false)}}/>}
  <Field aria-label="الكمية" keyboardType="numeric" value={quantity} disabled={blocked} onChangeText={v=>{setQuantity(v);setReview(false)}}/>
  {selected?<Field aria-label="مرجع التسليم" value={reference} disabled={blocked} onChangeText={v=>{setReference(v);setReview(false)}}/>:null}
  {review?<Stack gap="sm">
   <Body>{selected?'تأكيد استلام':'تأكيد شراء'} {units} {selected?order?.unit:unit} · {selected?reference:supplier}؟</Body>
   <Button disabled={blocked||!valid} onPress={submit}>تأكيد</Button>
   <Button variant="secondary" disabled={blocked} onPress={()=>setReview(false)}>رجوع</Button>
  </Stack>:<Button disabled={blocked||!valid} onPress={()=>setReview(true)}>مراجعة {selected?'الاستلام':'أمر الشراء'}</Button>}
  {selected?<Button variant="secondary" disabled={blocked} onPress={()=>choose(null)}>إنشاء أمر شراء</Button>:null}
 </Card>
}
