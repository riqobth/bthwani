import {parseIntegerInput,ServiceError,type StockCountInput,type StockCountReceipt,type CountApprovalHistory} from '@bthwani/api-client';
import {Banner,Body,Button,Card,Field,Stack} from '@bthwani/ui-expo/components';
import {useRef,useState} from 'react';
import {merchantRequestId,supportsMerchantRequestId} from '../request-id';
import {StockTransferStorageError} from './stock-transfer-slot';
import {validCountReason} from '@bthwani/api-client';

export type StockCountActions={
 history:(itemId:number,stockId:string,before?:string)=>Promise<CountApprovalHistory|null>;
 recovery:(itemId:number,stockId:string)=>StockCountInput|'unverified'|'different-offer'|'unavailable'|null;
 count:(itemId:number,stockId:string,input:StockCountInput)=>Promise<StockCountReceipt>;
};
type CountDetail={itemId:number;stockId:string;unit:string;availableQty:number;heldQty:string;
 expectedMovement?:string;branchId?:string;branchName?:string};
export function StockCountPanel({detail,actions,busy,onReload}:{detail:CountDetail;actions:StockCountActions;busy:boolean;onReload:()=>void}){
 const [raw,setRaw]=useState('');
 const [reason,setReason]=useState('');
 const [confirm,setConfirm]=useState(false);
 const [running,setRunning]=useState(false);
 const [message,setMessage]=useState('');
 const [evidence,setEvidence]=useState<StockCountReceipt|null>(null);
 const lock=useRef(false);
 const recovery=actions.recovery(detail.itemId,detail.stockId);
 const pending=typeof recovery==='object'?recovery:null;
 const qty=parseIntegerInput(raw,0,2147483647);
 const movement=detail.expectedMovement;
 const blocked=busy||running;
 const allowed=qty!==null&&BigInt(qty)>=BigInt(detail.heldQty)&&validCountReason(reason.trim())&&!!movement&&supportsMerchantRequestId()&&recovery===null;
 async function submit(){
  if(lock.current||busy||typeof recovery==='string')return;
  const input=pending??(allowed&&confirm&&qty!==null&&movement?{
   requestId:merchantRequestId(),stockId:detail.stockId,expectedMovement:movement,physicalQty:qty,reason:reason.trim(),
   ...(detail.branchId?{branchId:detail.branchId}:{})
  }:null);
  if(!input)return;
  lock.current=true;setRunning(true);setConfirm(false);setMessage('');setEvidence(null);
  try{
   const receipt=await actions.count(detail.itemId,detail.stockId,input);
   setEvidence(receipt);
   setRaw('');setReason('');setMessage('سُجّل الجرد. حدّث الأرصدة قبل جرد جديد.');
   if(detail.branchId)onReload();
  }catch(error){
   if(error instanceof StockTransferStorageError)setMessage('لم يُرسل الجرد لتعذر حفظ مرجع الاسترجاع.');
   else if(error instanceof ServiceError&&[400,409].includes(error.status)){
    setMessage('لم يُسجّل الجرد. حدّث الرصيد وراجع الكمية قبل المحاولة.');onReload();
   }else setMessage('النتيجة غير مؤكدة. أعد التحقق من نفس الجرد.');
  }finally{lock.current=false;setRunning(false)}
 }
 return <Card gap="sm" padding="md" testID={detail.branchId?'stock-count-'+detail.branchId:'stock-count-central'}>
  <Body emphasis="strong">{detail.branchName?'جرد '+detail.branchName:'جرد الرصيد غير المنقول إلى الفروع'}</Body>
  <Body>أدخل العدد الموجود فعليًا في هذا الموقع شاملًا المحجوز. للرصيد المسجل بدفعات استخدم جرد الدفعات حسب الموقع.</Body>
  <Body>المتاح {detail.availableQty} {detail.unit} · المحجوز {detail.heldQty} {detail.unit}</Body>
  {message?<Banner tone="info" role="status">{message}</Banner>:null}
  {evidence?.reason?<Body>الفرق {evidence.differenceQty} · السبب {evidence.reason} · اعتمد مالك المتجر</Body>:null}
  {typeof recovery==='string'?<Banner tone="warning" role="alert">تعذر بدء جرد جديد. تحقق من الحساب أو افتح العرض صاحب العملية المعلقة.</Banner>:null}
  {pending?<Button disabled={blocked} onPress={submit}>إعادة التحقق من الجرد</Button>:<>
   <Field aria-label="العدد الفعلي" keyboardType="numeric" value={raw} onChangeText={value=>{setRaw(value);setConfirm(false)}} disabled={blocked}/>
   <Field label="سبب الجرد أو الفرق" value={reason} onChangeText={value=>{setReason(value);setConfirm(false)}} disabled={blocked}/>
   {qty!==null&&BigInt(qty)<BigInt(detail.heldQty)?<Body color="warning">العدد أقل من المحجوز. راجع الالتزامات أولًا.</Body>:null}
   {confirm?<Stack gap="sm">
    <Body>المتوقع {String(BigInt(detail.availableQty)+BigInt(detail.heldQty))} · الفعلي {qty} · الفرق {String(BigInt(qty??0)-BigInt(detail.availableQty)-BigInt(detail.heldQty))} {detail.unit}</Body>
    <Body>السبب: {reason.trim()} · اعتماد الجرد بصفتك مالك المتجر</Body>
    <Button disabled={blocked||!allowed} onPress={submit}>تأكيد الجرد</Button>
    <Button disabled={blocked} onPress={()=>setConfirm(false)}>رجوع عن الجرد</Button>
   </Stack>:<Button disabled={blocked||!allowed} onPress={()=>setConfirm(true)}>مراجعة الجرد</Button>}
  </>}
 </Card>;
}
