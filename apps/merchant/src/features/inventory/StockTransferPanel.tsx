import { parseIntegerInput,ServiceError,type StockLocationBalances,type StockTransferInput,type StockTransferReceipt } from '@bthwani/api-client';
import { Banner,Body,Button,Card,Field,Stack } from '@bthwani/ui-expo/components';
import { useRef,useState } from 'react';
import { merchantRequestId,supportsMerchantRequestId } from '../request-id';
import { StockTransferStorageError } from './stock-transfer-slot';
import {CountApprovalHistoryPanel} from './CountApprovalHistoryPanel';
import {StockCountPanel,type StockCountActions} from './StockCountPanel';
import {StockReceivingPanel,type StockReceivingActions} from './StockReceivingPanel';

export type StockLocationActions={
 recovery:(itemId:number,stockId:string)=>StockTransferInput|'unverified'|'different-offer'|'unavailable'|null;
 read:(itemId:number)=>Promise<StockLocationBalances>;
 transfer:(itemId:number,stockId:string,input:StockTransferInput)=>Promise<StockTransferReceipt>;
};

class StockChanged extends Error {}

export function StockTransferPanel({itemId,stockId,actions,counts,receiving,busy,onReloadDetail}:{itemId:number;stockId:string;actions:StockLocationActions;counts:StockCountActions;receiving:StockReceivingActions;busy:boolean;onReloadDetail:()=>void}){
 const [current,setCurrent]=useState<StockLocationBalances>();
 const [branchId,setBranch]=useState('');
 const [quantity,setQuantity]=useState('');
 const recovery=actions.recovery(itemId,stockId);
 const pending=typeof recovery==='object'?recovery:null;
 const [confirming,setConfirming]=useState<StockTransferInput['direction']>();
 const [message,setMessage]=useState('');
 const [detailChanged,setDetailChanged]=useState(false);
 const [running,setRunning]=useState(false);
 const locked=useRef(false);
 const selected=current?.branches.find(b=>b.id===branchId);
 const amount=parseIntegerInput(quantity,1,2147483647);
 const blocked=busy||running;
 const canSend=current?.stockId===stockId&&!!selected&&!!amount&&recovery===null&&!blocked&&supportsMerchantRequestId();

 async function readCurrent(){
  const result=await actions.read(itemId);
  if(result.itemId!==itemId||result.stockId!==stockId)throw new StockChanged();
  return result;
 }
 function readFailed(error:unknown){
  setCurrent(undefined);setBranch('');setQuantity('');setConfirming(undefined);
  setDetailChanged(error instanceof StockChanged);
  setMessage(error instanceof StockChanged?'تغيّرت هوية المخزون. حدّث تفاصيل المخزون قبل النقل.':'تعذّر قراءة أرصدة المواقع. أعد المحاولة.');
 }
 function reloadBalances(){
  void readCurrent().then(setCurrent).catch(readFailed);
 }

 async function load(){
  if(locked.current||busy)return;
  locked.current=true;setRunning(true);setMessage('');setDetailChanged(false);setConfirming(undefined);
  try{setCurrent(await readCurrent())}
  catch(error){readFailed(error)}
  finally{locked.current=false;setRunning(false)}
 }
 async function submit(){
  if(locked.current||busy||typeof recovery==='string')return;
  const request=pending??(current&&current.stockId===stockId&&confirming&&selected&&amount?{requestId:merchantRequestId(),branchId:selected.id,
   direction:confirming,quantity:amount,revision:current.revision}:null);
  if(!request)return;
  locked.current=true;setRunning(true);setMessage('');setConfirming(undefined);
  try{
   await actions.transfer(itemId,stockId,request);
   setQuantity('');
   try{setCurrent(await readCurrent());setMessage('سُجّل النقل مرة واحدة.')}
   catch(error){
    readFailed(error);
    setMessage(error instanceof StockChanged?'سُجّل النقل مرة واحدة. تغيّرت هوية المخزون. حدّث تفاصيل المخزون قبل النقل.':'سُجّل النقل، لكن تعذّر تحديث الأرصدة. حدّثها قبل نقل جديد.');
   }
  }catch(error){
   if(error instanceof StockTransferStorageError){
    setMessage('لم يُرسل النقل لأن التطبيق لم يتمكن من حفظ مرجع الاسترجاع.');
   }else if(error instanceof ServiceError&&[400,409].includes(error.status)){
    setCurrent(undefined);setMessage('لم يُسجّل النقل. حدّث الأرصدة وتحقّق من الكمية والفرع.');
   }else{
    setMessage('النتيجة غير مؤكدة. أعِد التحقق بإرسال نفس الطلب؛ لا تُنشئ نقلًا جديدًا.');
   }
  }finally{locked.current=false;setRunning(false)}
 }
 return <Card gap="sm" padding="md">
  <Button disabled={blocked||!!pending} onPress={load}>{current?'تحديث أرصدة المواقع':'عرض أرصدة المواقع'}</Button>
  {message?<Banner tone="info" role="status">{message}</Banner>:null}
  {detailChanged?<Button disabled={blocked} onPress={onReloadDetail}>إعادة تحميل تفاصيل المخزون</Button>:null}
  {recovery==='different-offer'?<Banner tone="warning" role="status">هناك نقل غير مؤكّد لهذا المخزون. افتح تفاصيل العرض الذي بدأ النقل.</Banner>:null}
  {recovery==='unavailable'?<Banner tone="danger" role="alert">سجل الاسترجاع غير متاح. لا يمكن تسجيل نقل جديد بأمان من هذه الجلسة.</Banner>:null}
  {recovery==='unverified'?<Banner tone="warning" role="status">لا يمكن بدء نقل دون التحقق من الحساب.</Banner>:null}
  {pending?<Stack gap="sm">
   {!message?<Body role="status">هناك نقل غير مؤكّد. تحقّق من نفس العملية قبل تسجيل نقل جديد.</Body>:null}
   <Button disabled={blocked} onPress={submit}>إعادة التحقق من النقل</Button>
  </Stack>:null}
  {current?<>
   <Body>المتاح للشراء الآن: {current.availableQty} {current.unit}</Body>
   <Body>لا يمكن نقل الوحدات المحجوزة. طلبات الاستلام من فرع منشور تُحجز من رصيده.</Body>
   {current.branches.length?current.branches.map(branch=><Button key={branch.id}
    variant={branchId===branch.id?'primary':'ghost'} disabled={blocked||!!pending||!!confirming}
    onPress={()=>setBranch(branch.id)}>{branch.name} · {branch.availableQty} {current.unit}{branch.enabled?'':' · متوقف'}{branch.heldQty&&branch.heldQty!=='0'?' · محجوز: '+branch.heldQty:''}</Button>):
    <Body>أضف فرعًا من إعدادات المتجر قبل تسجيل النقل.</Body>}
   {current.lastTransfer?<Body>آخر نقل: {current.lastTransfer.quantity} {current.lastTransfer.unit} {current.lastTransfer.direction==='to_branch'?'إلى':'من'} {current.lastTransfer.branchName}</Body>:null}
   {selected?.countBasis&&selected.heldQty!==undefined?<StockCountPanel key={selected.countBasis.stockId}
    detail={{itemId,stockId:selected.countBasis.stockId,expectedMovement:selected.countBasis.expectedMovement,
     branchId:selected.id,branchName:selected.name,unit:current.unit,availableQty:selected.availableQty,heldQty:selected.heldQty}}
    actions={counts} busy={blocked||!!confirming||!!pending}
    onReload={reloadBalances}/>:null}
   {selected?.countBasis?<CountApprovalHistoryPanel key={'approval-'+selected.countBasis.stockId} itemId={itemId} stockId={selected.countBasis.stockId} read={counts.history} busy={blocked}/>:null}
   {selected?<StockReceivingPanel key={'receive-'+selected.id} detail={{itemId,stockId,branchId:selected.id,
    branchName:selected.name,enabled:selected.enabled,unit:current.unit,availableQty:selected.availableQty}}
    actions={receiving} busy={blocked||!!confirming||!!pending}
    onReload={reloadBalances}/>:null}
   {selected&&!pending?<Field aria-label="كمية نقل المخزون" placeholder="كمية النقل" keyboardType="numeric"
    value={quantity} onChangeText={setQuantity} disabled={blocked||!!confirming}/>:null}
   {selected&&!confirming&&!pending?<Stack flexDirection="row" flexWrap="wrap" gap="sm">
    <Button disabled={!canSend||!selected.enabled||amount!>current.availableQty} onPress={()=>setConfirming('to_branch')}>نقل إلى الفرع</Button>
    <Button disabled={!canSend||amount!>selected.availableQty} onPress={()=>setConfirming('from_branch')}>إرجاع من الفرع</Button>
   </Stack>:null}
   {confirming&&selected?<Stack gap="sm">
    <Body>أكّد فقط بعد نقل {amount} {current.unit} فعليًا {confirming==='to_branch'?'إلى':'من'} {selected.name}.</Body>
    <Button disabled={blocked} onPress={submit}>تأكيد نقل المخزون</Button>
    <Button disabled={blocked} onPress={()=>setConfirming(undefined)}>رجوع عن النقل</Button>
   </Stack>:null}
  </>:null}
 </Card>;
}
