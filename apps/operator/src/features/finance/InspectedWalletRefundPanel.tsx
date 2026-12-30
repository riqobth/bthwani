import {useCallback,useEffect,useRef,useState} from 'react';
import {Alert,Button,Card,Descriptions,Space,Typography} from 'antd';
import {formatMoney,isNonNilUuid,ServiceError,type InspectedWalletRefundPreview,type InspectedWalletRefund,type InspectedWalletRefundInput,type Session,type productClient} from '@bthwani/api-client';
import {useOperatorScopedAccess} from '../session/useOperatorScopedAccess';

type Client=ReturnType<typeof productClient>;
type RefundInput=Omit<InspectedWalletRefundInput,'reason'>&{reason:'full_return_verified'|'partial_return_verified'};
type RefundResult=InspectedWalletRefund|Awaited<ReturnType<Client['operatorPartialInspectedWalletRefund']>>;
type Preview=InspectedWalletRefundPreview&{soldQuantity?:number;returnedQuantity?:number};
type Pending={input:RefundInput;preview:Preview};

function readPending(key:string,orderId:number,itemId:number,partial:boolean):Pending|undefined{
 const raw=localStorage.getItem(key);
 if(!raw)return undefined;
 const value=JSON.parse(raw) as Pending;
 const p=value?.preview,c=value?.input;
 const positive=(n:unknown)=>Number.isSafeInteger(n)&&Number(n)>0;
 if(!p||!c||p.status!=='eligible'||p.orderId!==orderId||p.itemId!==itemId||
  !/^[A-Z]{3}$/.test(p.currency)||!positive(p.amountMinor)||p.walletMinor!==p.amountMinor||p.cashMinor!==0||
  !Number.isSafeInteger(p.merchantMinor)||p.merchantMinor<0||!Number.isSafeInteger(p.platformMinor)||p.platformMinor<0||
  p.merchantMinor+p.platformMinor!==p.amountMinor||!positive(p.holdEntryId)||!positive(p.settlementEntryId)||
  !/^[a-f0-9]{64}$/.test(p.evidenceVersion)||c.version!==p.evidenceVersion||
  (partial&&(typeof p.soldQuantity!=='number'||!positive(p.soldQuantity)||typeof p.returnedQuantity!=='number'||!positive(p.returnedQuantity)||p.returnedQuantity>p.soldQuantity))||
  c.reason!==(partial?'partial_return_verified':'full_return_verified')||!isNonNilUuid(c.requestId))throw new Error('Invalid saved refund');
 return value;
}

export function InspectedWalletRefundPanel({client,session,orderId,itemId,title,partial,soldQuantity,returnedQuantity,onUnauthorized,onForbidden,onClose}:{
 client:Client;session:Session;orderId:number;itemId:number;title:string;
 partial:boolean;soldQuantity:number;returnedQuantity:number;
 onUnauthorized:()=>void;onForbidden:()=>void;onClose:()=>void;
}){
 const {handle:handleScopedError}=useOperatorScopedAccess(client,session,onUnauthorized,onForbidden);
 const [result,setResult]=useState<RefundResult>();
 const [pending,setPending]=useState<Pending>();
 const [busy,setBusy]=useState(false),[confirm,setConfirm]=useState(false);
 const [readReady,setReadReady]=useState(false),[error,setError]=useState(''),[notice,setNotice]=useState('');
 const running=useRef(false),generation=useRef(0);
 const scope=client.context(session);
 const key=scope&&/^[a-f0-9]{64}$/.test(scope)?`bthwani.inspected-refund.v1.${scope}.${orderId}.${itemId}`:undefined;
 const readRefund=useCallback(()=>partial?client.operatorPartialInspectedWalletRefund(session,orderId,itemId):
  client.operatorInspectedWalletRefund(session,orderId,itemId),[client,session,orderId,itemId,partial]);

 const report=useCallback((e:unknown)=>{
  if(e instanceof ServiceError&&(e.status===401||e.status===403)){
   setResult(undefined);
   handleScopedError(e);
   if(e.status===403)setError('لا تتوفر صلاحية معالجة الاسترداد لهذا الحساب.');
  }
  else setError('تعذّر التحقق من نتيجة الاسترداد. أعد قراءة الحالة.');
 },[handleScopedError]);

 const load=useCallback(async()=>{
  const current=++generation.current;
  setBusy(true);setReadReady(false);setConfirm(false);setError('');setResult(undefined);
  try{
   if(!key)throw new Error('Missing account scope');
   const saved=readPending(key,orderId,itemId,partial);
   setPending(saved);
   const next=await readRefund();
   if(current!==generation.current)return;
   setResult(next);setReadReady(true);
   if(next.status==='recorded'&&saved){
    localStorage.removeItem(key);setPending(undefined);
    setNotice(next.requestId===saved.input.requestId&&next.evidenceVersion===saved.input.version?
     'تم التحقق من قيد الاسترداد المسجّل.':'الاسترداد مسجّل بطلب آخر. لم يُعد إرسال الطلب المحفوظ.');
   }
  }catch(e){
   if(current!==generation.current)return;
   // A 409 is an authoritative ineligible read. A saved command can still
   // be resolved by replaying its original version and request identifier.
   if(e instanceof ServiceError&&e.status===409){setReadReady(true);setError('الأدلة الحالية غير مؤهلة للاسترداد.');}
   else report(e);
  }finally{if(current===generation.current)setBusy(false);}
 },[orderId,itemId,key,partial,readRefund,report]);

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
   const receipt=saved.input.reason==='partial_return_verified'?
    await client.recordPartialInspectedWalletRefund(session,orderId,itemId,{...saved.input,reason:'partial_return_verified'}):
    await client.recordInspectedWalletRefund(session,orderId,itemId,{...saved.input,reason:'full_return_verified'});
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
     const next=await readRefund();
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
     const next=await readRefund();
     if(current!==generation.current)return;
     setResult(next);setReadReady(true);
     if(next.status==='recorded'){
      localStorage.removeItem(key);setPending(undefined);
      setNotice(next.requestId===saved.input.requestId&&next.evidenceVersion===saved.input.version?
       'تم التحقق من الاسترداد المسجّل دون تكرار الإجراء.':'الاسترداد مسجّل بطلب آخر. لم يُعد إرسال الطلب المحفوظ.');
     }else setNotice('لم تظهر نتيجة مسجّلة بعد. يمكنك استعادة الطلب الأصلي.');
    }catch(readError){
     if(current!==generation.current)return;
     if(readError instanceof ServiceError&&readError.status===409){setReadReady(true);setError('الأدلة الحالية غير مؤهلة. استعد الطلب الأصلي لحسم نتيجته.');}
     else report(readError);
    }
   }
  }finally{running.current=false;if(current===generation.current)setBusy(false);}
 }
 const preview:Preview|undefined=pending?.preview??(result?.status==='eligible'?result:undefined);
 const details:(RefundResult & {soldQuantity?:number;returnedQuantity?:number})|undefined=result?.status==='recorded'?result:preview;
 function confirmCommand(){
  if(!preview||busy||!readReady)return;
  const command=pending??{preview,input:{requestId:crypto.randomUUID(),version:preview.evidenceVersion,
   reason:partial?'partial_return_verified' as const:'full_return_verified' as const}};
  void submit(command);
 }
 return <Card size="small" title={`استرداد الطلب ${orderId} · ${title}`}>
  <Space orientation="vertical" size="middle">
   <Typography.Text>استرداد تجريبي إلى الرصيد الداخلي فقط، دون تحويل خارجي.</Typography.Text>
   {error?<Alert type="warning" title={error} role="alert"/>:null}
   {notice?<Typography.Text role="status">{notice}</Typography.Text>:null}
   {busy?<Typography.Text role="status">جارٍ التحقق…</Typography.Text>:null}
   {details?<Descriptions size="small" column={1} items={[
    {key:'quantity',label:'الكمية المفحوصة للإرجاع',children:`${details.returnedQuantity??returnedQuantity} من ${details.soldQuantity??soldQuantity}`},
    {key:'amount',label:'المبلغ إلى رصيد العميل',children:formatMoney(details.amountMinor,details.currency)},
    {key:'wallet',label:'الدفع الأصلي من الرصيد الداخلي',children:formatMoney(details.walletMinor,details.currency)},
    {key:'merchant',label:'مصدر الاسترداد من رصيد التاجر',children:formatMoney(details.merchantMinor,details.currency)},
    {key:'funding',label:'عكس دعم المنصة من رصيد التاجر',children:details.fundingReversalMinor===undefined?'لا ينطبق':formatMoney(details.fundingReversalMinor,details.currency)},
    {key:'platform',label:'مصدر الاسترداد من إيراد المنصة',children:formatMoney(details.platformMinor,details.currency)},
    {key:'hold',label:'مرجع الحجز الأصلي',children:details.holdEntryId},
    {key:'settlement',label:'مرجع التسوية الأصلية',children:details.settlementEntryId},
   ]}/>:null}
   {result?.status==='recorded'?<Typography.Text type="success">مسجّل · مرجع القيد {result.refundEntryId}</Typography.Text>:null}
   {readReady&&!busy&&(pending||result?.status==='eligible')?(confirm?<>
    <Typography.Text>{pending?'سيُعاد إرسال الطلب الأصلي بالمرجع والإصدار نفسيهما.':
     partial?'أؤكد التحقق من الكمية المرتجعة ومن مصادر التمويل والمبلغ الموضّح.':
      'أؤكد التحقق من إرجاع كامل البند ومن مصادر التمويل والمبلغ الموضّح.'}</Typography.Text>
    <Button type="primary" onClick={confirmCommand}>{pending?'تأكيد استعادة الطلب الأصلي':'تأكيد تسجيل الاسترداد'}</Button>
    <Button onClick={()=>setConfirm(false)}>رجوع</Button>
   </>:<Button type="primary" onClick={()=>setConfirm(true)}>{pending?'مراجعة استعادة الطلب الأصلي':'مراجعة وتأكيد الاسترداد'}</Button>):null}
   <Button disabled={busy} onClick={()=>{setNotice('');void load();}}>إعادة قراءة الحالة</Button>
   <Button disabled={busy} onClick={onClose}>إغلاق</Button>
  </Space>
 </Card>;
}
