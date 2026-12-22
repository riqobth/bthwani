import {useCallback,useEffect,useRef,useState} from 'react';
import {Alert,Button,Card,Descriptions,Space,Typography} from 'antd';
import {formatMoney,isNonNilUuid,ServiceError,type InspectedWalletRefundPreview,type InspectedWalletRefund,type InspectedWalletRefundInput,type Session,type productClient} from '@bthwani/api-client';

type Client=ReturnType<typeof productClient>;
type Pending={input:InspectedWalletRefundInput;preview:InspectedWalletRefundPreview};

function readPending(key:string,orderId:number,itemId:number):Pending|undefined{
 const raw=localStorage.getItem(key);
 if(!raw)return undefined;
 const value=JSON.parse(raw) as Pending;
 const p=value?.preview,c=value?.input;
 const positive=(n:unknown)=>Number.isSafeInteger(n)&&Number(n)>0;
 if(!p||!c||p.status!=='eligible'||p.orderId!==orderId||p.itemId!==itemId||
  !/^[A-Z]{3}$/.test(p.currency)||!positive(p.amountMinor)||p.walletMinor!==p.amountMinor||p.cashMinor!==0||
  !positive(p.merchantMinor)||!Number.isSafeInteger(p.platformMinor)||p.platformMinor<0||
  p.merchantMinor+p.platformMinor!==p.amountMinor||!positive(p.holdEntryId)||!positive(p.settlementEntryId)||
  !/^[a-f0-9]{64}$/.test(p.evidenceVersion)||c.version!==p.evidenceVersion||
  c.reason!=='full_return_verified'||!isNonNilUuid(c.requestId))throw new Error('Invalid saved refund');
 return value;
}

export function InspectedWalletRefundPanel({client,session,orderId,itemId,title,onUnauthorized,onForbidden,onClose}:{
 client:Client;session:Session;orderId:number;itemId:number;title:string;
 onUnauthorized:()=>void;onForbidden:()=>void;onClose:()=>void;
}){
 const [result,setResult]=useState<InspectedWalletRefund>();
 const [pending,setPending]=useState<Pending>();
 const [busy,setBusy]=useState(false),[confirm,setConfirm]=useState(false);
 const [readReady,setReadReady]=useState(false),[error,setError]=useState(''),[notice,setNotice]=useState('');
 const running=useRef(false),generation=useRef(0);
 const scope=client.context(session);
 const key=scope&&/^[a-f0-9]{64}$/.test(scope)?`bthwani.inspected-refund.v1.${scope}.${orderId}.${itemId}`:undefined;

 const report=useCallback((e:unknown)=>{
  if(e instanceof ServiceError&&e.status===401)onUnauthorized();
  else if(e instanceof ServiceError&&e.status===403)onForbidden();
  else setError('تعذّر التحقق من نتيجة الاسترداد. أعد قراءة الحالة.');
 },[onUnauthorized,onForbidden]);

 const load=useCallback(async()=>{
  const current=++generation.current;
  setBusy(true);setReadReady(false);setConfirm(false);setError('');setResult(undefined);
  try{
   if(!key)throw new Error('Missing account scope');
   const saved=readPending(key,orderId,itemId);
   setPending(saved);
   const next=await client.operatorInspectedWalletRefund(session,orderId,itemId);
   if(current!==generation.current)return;
   setResult(next);setReadReady(true);
   if(next.status==='recorded'&&saved){
    localStorage.removeItem(key);setPending(undefined);
    setNotice('تم التحقق من قيد الاسترداد المسجّل.');
   }
  }catch(e){
   if(current!==generation.current)return;
   // A 409 is an authoritative ineligible read. A saved command can still
   // be resolved by replaying its original version and request identifier.
   if(e instanceof ServiceError&&e.status===409){setReadReady(true);setError('الأدلة الحالية غير مؤهلة للاسترداد.');}
   else report(e);
  }finally{if(current===generation.current)setBusy(false);}
 },[client,session,orderId,itemId,key,report]);

 useEffect(()=>{
  void load();
  return ()=>{generation.current++;};
 },[load]);

 async function submit(saved:Pending){
  if(running.current||!key||!readReady)return;
  running.current=true;
  const current=++generation.current;
  setBusy(true);setConfirm(false);setError('');setNotice('');
  try{
   // Save the exact command before sending so a lost response or reload can recover it.
   localStorage.setItem(key,JSON.stringify(saved));
   setPending(saved);
   const receipt=await client.recordInspectedWalletRefund(session,orderId,itemId,saved.input);
   if(current!==generation.current)return;
   if(receipt.status!=='recorded'||receipt.requestId!==saved.input.requestId||
    receipt.evidenceVersion!==saved.input.version)throw new Error('Unexpected refund receipt');
   localStorage.removeItem(key);setPending(undefined);setResult(receipt);
   setNotice('سُجّل الاسترداد في الرصيد الداخلي.');
  }catch(e){
   if(current!==generation.current)return;
   setReadReady(false);
   if(e instanceof ServiceError&&[401,403].includes(e.status)){report(e);return;}
   if(e instanceof ServiceError&&e.status===409){
    // The command was rejected. Read the current result before discarding it.
    try{
     const next=await client.operatorInspectedWalletRefund(session,orderId,itemId);
     if(current!==generation.current)return;
     localStorage.removeItem(key);setPending(undefined);setResult(next);setReadReady(true);
     setNotice(next.status==='recorded'?'الاسترداد مسجّل بالفعل.':'تغيّرت الأدلة. راجع الحالة المحدّثة قبل التأكيد.');
    }catch(readError){
     if(current!==generation.current)return;
     if(readError instanceof ServiceError&&readError.status===409){
      localStorage.removeItem(key);setPending(undefined);setReadReady(true);
      setError('لم تعد الأدلة مؤهلة للاسترداد.');
     }else report(readError);
    }
   }else{
    // Read the original item before offering any replay of this command.
    try{
     const next=await client.operatorInspectedWalletRefund(session,orderId,itemId);
     if(current!==generation.current)return;
     setResult(next);setReadReady(true);
     if(next.status==='recorded'){
      localStorage.removeItem(key);setPending(undefined);setNotice('تم التحقق من الاسترداد المسجّل دون تكرار الإجراء.');
     }else setNotice('لم تظهر نتيجة مسجّلة بعد. يمكنك استعادة الطلب الأصلي.');
    }catch(readError){
     if(current!==generation.current)return;
     if(readError instanceof ServiceError&&readError.status===409){setReadReady(true);setError('الأدلة الحالية غير مؤهلة. استعد الطلب الأصلي لحسم نتيجته.');}
     else report(readError);
    }
   }
  }finally{running.current=false;if(current===generation.current)setBusy(false);}
 }
 const preview=pending?.preview??(result?.status==='eligible'?result:undefined);
 function confirmCommand(){
  if(!preview||busy||!readReady)return;
  const command=pending??{preview,input:{requestId:crypto.randomUUID(),version:preview.evidenceVersion,reason:'full_return_verified' as const}};
  void submit(command);
 }
 return <Card size="small" title={`استرداد الطلب ${orderId} · ${title}`}>
  <Space orientation="vertical" size="middle">
   <Typography.Text>استرداد تجريبي إلى الرصيد الداخلي فقط، دون تحويل خارجي.</Typography.Text>
   {error?<Alert type="warning" title={error} role="alert"/>:null}
   {notice?<Typography.Text role="status">{notice}</Typography.Text>:null}
   {busy?<Typography.Text role="status">جارٍ التحقق…</Typography.Text>:null}
   {preview?<Descriptions size="small" column={1} items={[
    {key:'amount',label:'المبلغ إلى رصيد العميل',children:formatMoney(preview.amountMinor,preview.currency)},
    {key:'wallet',label:'الدفع الأصلي من الرصيد الداخلي',children:formatMoney(preview.walletMinor,preview.currency)},
    {key:'merchant',label:'مصدر الاسترداد من رصيد التاجر',children:formatMoney(preview.merchantMinor,preview.currency)},
    {key:'platform',label:'مصدر الاسترداد من إيراد المنصة',children:formatMoney(preview.platformMinor,preview.currency)},
    {key:'hold',label:'مرجع الحجز الأصلي',children:preview.holdEntryId},
    {key:'settlement',label:'مرجع التسوية الأصلية',children:preview.settlementEntryId},
   ]}/>:null}
   {result?.status==='recorded'?<Typography.Text type="success">مسجّل · مرجع القيد {result.refundEntryId}</Typography.Text>:null}
   {readReady&&!busy&&(pending||result?.status==='eligible')?(confirm?<>
    <Typography.Text>{pending?'سيُعاد إرسال الطلب الأصلي بالمرجع والإصدار نفسيهما.':'أؤكد التحقق من إرجاع كامل البند ومن مصادر التمويل والمبلغ الموضّح.'}</Typography.Text>
    <Button type="primary" onClick={confirmCommand}>{pending?'تأكيد استعادة الطلب الأصلي':'تأكيد تسجيل الاسترداد'}</Button>
    <Button onClick={()=>setConfirm(false)}>رجوع</Button>
   </>:<Button type="primary" onClick={()=>setConfirm(true)}>{pending?'مراجعة استعادة الطلب الأصلي':'مراجعة وتأكيد الاسترداد'}</Button>):null}
   <Button disabled={busy} onClick={()=>{setNotice('');void load();}}>إعادة قراءة الحالة</Button>
   <Button disabled={busy} onClick={onClose}>إغلاق</Button>
  </Space>
 </Card>;
}
