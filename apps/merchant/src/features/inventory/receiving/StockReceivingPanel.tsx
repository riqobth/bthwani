import type { StockReceivingActions } from '../contracts';
import { parseIntegerInput, ServiceError, validStockReceiptInput, type StockDetail } from '@bthwani/api-client';
import { Banner, Body, Button, Card, Field, Stack } from '@bthwani/ui/components';
import { useRef, useState } from 'react';
import { merchantRequestId, supportsMerchantRequestId } from '../../../commands/request-id';
import { CommandStorageError } from '../../../commands/command-slot';

type ReceivingDetail=Pick<StockDetail,'itemId'|'stockId'|'unit'|'availableQty'>&{branchId?:string;branchName?:string;enabled?:boolean};
export function StockReceivingPanel({detail,actions,busy,onReload}:{detail:ReceivingDetail;actions:StockReceivingActions;busy:boolean;onReload:()=>void}){
 const [quantity,setQuantity]=useState(''),[reference,setReference]=useState('');
 const [confirm,setConfirm]=useState(false),[message,setMessage]=useState(''),[running,setRunning]=useState(false);
 const lock=useRef(false);
 const recovery=actions.recovery(detail.itemId,detail.stockId,detail.branchId);
 const pending=typeof recovery==='object'?recovery:null;
 const units=parseIntegerInput(quantity,1,2147483647);
 const valid=units!==null&&validStockReceiptInput({requestId:detail.stockId,stockId:detail.stockId,quantity:units,reference})&&
  detail.availableQty+units<=2147483647&&detail.enabled!==false&&supportsMerchantRequestId()&&recovery===null;
 async function submit(){
  if(lock.current||busy||typeof recovery==='string')return;
  const input=pending??(confirm&&valid&&units!==null?{requestId:merchantRequestId(),stockId:detail.stockId,quantity:units,reference,
   ...(detail.branchId?{branchId:detail.branchId}:{})}:null);
  if(!input)return;
  lock.current=true;setRunning(true);setConfirm(false);setMessage('');
  try{
   await actions.receive(detail.itemId,detail.stockId,input);
   setQuantity('');setReference('');setMessage('سُجّل الاستلام في المخزون.');
   // Branch balances are loaded separately from the central stock snapshot.
   if(detail.branchId)onReload();
  }catch(error){
   if(error instanceof CommandStorageError)setMessage('لم يُرسل الاستلام لتعذر حفظ مرجع الاسترجاع.');
   else if(error instanceof ServiceError&&[400,409].includes(error.status)){
    setMessage('لم يُسجّل الاستلام. راجع الكمية ومرجع التسليم قبل المحاولة.');onReload();
   }else setMessage('النتيجة غير مؤكدة. أعد التحقق من نفس الاستلام.');
  }finally{lock.current=false;setRunning(false)}
 }
 const blocked=busy||running;
 return <Card gap="sm" padding="md" testID={detail.branchId?'stock-receiving-'+detail.branchId:'stock-receiving'}>
  <Body emphasis="strong">{detail.branchName?'استلام مخزون — '+detail.branchName:'استلام مخزون'}</Body>
  <Body>سجّل الكمية التي وصلت إلى {detail.branchName??'الرصيد غير المنقول'} ومرجع سطر التسليم.</Body>
  {message?<Banner tone="info" role="status">{message}</Banner>:null}
  {typeof recovery==='string'?<Banner tone="warning" role="alert">تعذر بدء استلام جديد. تحقق من الحساب أو افتح العرض صاحب العملية المعلقة.</Banner>:null}
  {pending?<Stack gap="sm">
   <Body>الاستلام المحفوظ {pending.quantity} {detail.unit} · المرجع {pending.reference}</Body>
   <Button disabled={blocked} onPress={submit}>إعادة التحقق من الاستلام</Button>
  </Stack>:<>
   <Field aria-label="كمية الاستلام" keyboardType="numeric" value={quantity} disabled={blocked} onChangeText={v=>{setQuantity(v);setConfirm(false)}}/>
   <Field aria-label="مرجع التسليم" value={reference} disabled={blocked} onChangeText={v=>{setReference(v);setConfirm(false)}}/>
   {confirm?<Stack gap="sm">
    <Body>تأكيد استلام {units} {detail.unit} بالمرجع {reference}؟</Body>
    <Button disabled={blocked||!valid} onPress={submit}>تأكيد الاستلام</Button>
    <Button disabled={blocked} onPress={()=>setConfirm(false)}>رجوع عن الاستلام</Button>
   </Stack>:<Button disabled={blocked||!valid} onPress={()=>setConfirm(true)}>مراجعة الاستلام</Button>}
  </>}
 </Card>;
}
