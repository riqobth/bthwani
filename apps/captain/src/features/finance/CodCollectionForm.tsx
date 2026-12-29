import {useEffect,useRef,useState} from 'react';
import {uuid} from 'expo';
import {formatMoney,isDefiniteWriteRejection,moneyInputText,parseMoneyInput,
 type CodPendingOrder,type ProductClient,type Session} from '@bthwani/api-client';
import {Banner,Body,Button,Field,Stack} from '@bthwani/ui/components';

import {codStorageKey,readCodAttempts,saveCodAttempt,removeCodAttempt,type CodAttempt as Attempt} from './cod-attempts';

export async function submitCodAttempt(client:ProductClient,session:Session,id:number,attempt:Attempt){
 if(attempt.kind==='collect')await client.recordCaptainCodCollection(session,id,attempt.requestId,attempt.netCashMinor);
 else await client.reportCaptainCodDiscrepancy(session,id,attempt.requestId,attempt.netCashMinor);
}

export function CodCollectionForm({order,client,session,onSaved}:{
 order:CodPendingOrder;client:ProductClient;session:Session;onSaved:()=>Promise<void>;
}){
 const key=codStorageKey(client.context(session));
 const [pending,setPending]=useState<Attempt|null|undefined>(undefined);
 const [different,setDifferent]=useState(false);
 const [amount,setAmount]=useState(()=>moneyInputText(order.totalMinor,order.currency)??'');
 const [message,setMessage]=useState('');
 const [storageError,setStorageError]=useState(false);
 const [readAttempt,setReadAttempt]=useState(0);
 const [busy,setBusy]=useState(false);
 const writing=useRef(false);
 useEffect(()=>{
  void readAttempt;
  let live=true;
  setPending(undefined);
  setStorageError(false);
  if(!key){setStorageError(true);return}
  void readCodAttempts(key).then(v=>{if(live)setPending(v[order.orderId]??null)},()=>{if(live)setStorageError(true)});
  return ()=>{live=false};
 },[key,readAttempt,order.orderId]);
 const minor=parseMoneyInput(amount,order.currency);
 async function submit(saved?:Attempt){
  if(!key||writing.current||pending===undefined)return;
  const net=saved?.netCashMinor??(different?minor:order.totalMinor);
  if(net===null||!Number.isSafeInteger(net)||net<0||(!different&&!saved&&net===0))return;
  const attempt=saved??{requestId:uuid.v4(),netCashMinor:net,currency:order.currency,kind:net===order.totalMinor?'collect' as const:'discrepancy' as const};
  writing.current=true;setBusy(true);setMessage('');
  try{
   if(!saved)await saveCodAttempt(key,order.orderId,attempt);
   setPending(attempt);
   await submitCodAttempt(client,session,order.orderId,attempt);
   await removeCodAttempt(key,order.orderId,attempt);
   setPending(null);
   setMessage(attempt.kind==='collect'?'سُجّل تحصيل النقد.':'سُجّل فرق النقد للمراجعة مع الدعم والمالية.');
   await onSaved();
  }catch(error){
   if(isDefiniteWriteRejection(error)&&[400,409].includes(error.status)){
    await removeCodAttempt(key,order.orderId,attempt);
    setPending(null);setMessage('تعذّر قبول المبلغ بالحالة الحالية. حدّث الطلب وراجع المبلغ.');
    await onSaved();
   }else{
    setMessage('لم تتأكد النتيجة. تحقّق من المحاولة المحفوظة قبل إدخال مبلغ آخر.');
   }
  }finally{writing.current=false;setBusy(false)}
 }
 if(storageError||!key)return <Stack gap="xs">
  <Banner tone="warning">تعذّر التحقق من محاولة التحصيل المحفوظة. حدّث الحساب أو تواصل مع الدعم.</Banner>
  <Button variant="ghost" onPress={()=>setReadAttempt(n=>n+1)}>إعادة التحقق</Button>
 </Stack>;
 if(pending===undefined)return <Body color="muted">جارٍ التحقق من محاولة التحصيل.</Body>;
 return <Stack gap="sm">
  {message?<Banner tone="warning" role="status">{message}</Banner>:null}
  {pending?<Stack gap="xs">
   <Body>محاولة محفوظة بمبلغ {formatMoney(pending.netCashMinor,order.currency)}.</Body>
   <Button disabled={busy} onPress={()=>void submit(pending)}>التحقق من المحاولة نفسها</Button>
  </Stack>:different?<Stack gap="xs">
   <Field label="صافي النقد الذي احتفظت به بعد إعادة الباقي" value={amount} onChangeText={setAmount} keyboardType="decimal-pad" disabled={busy}/>
   <Body color="muted">سيُحال الفرق إلى الدعم والمالية للمراجعة.</Body>
   <Button disabled={busy||minor===null||minor===order.totalMinor} onPress={()=>void submit()}>تسجيل الصافي الفعلي</Button>
   <Button variant="ghost" disabled={busy} onPress={()=>setDifferent(false)}>رجوع</Button>
  </Stack>:<>
   <Body color="muted">أكّد بعد استلام {formatMoney(order.totalMinor,order.currency)} فعليًا وإعادة الباقي إن وجد.</Body>
   <Button variant="primary" touchTarget disabled={busy} onPress={()=>void submit()}>تأكيد استلام النقد</Button>
   <Button variant="ghost" disabled={busy} onPress={()=>{setAmount(moneyInputText(order.totalMinor,order.currency)??'');setDifferent(true)}}>المبلغ الفعلي مختلف</Button>
  </>}
 </Stack>;
}
