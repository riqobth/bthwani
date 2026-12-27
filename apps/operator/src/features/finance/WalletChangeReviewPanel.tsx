import {formatProductDateTime} from '@bthwani/ui/shared/product-date-time';
import {useEffect,useRef,useState} from 'react';
import {Alert,Button,Card,Checkbox,Descriptions,Form,Input,Radio,Space,Tag,Typography} from 'antd';
import {isNonNilUuid,ServiceError,type productClient,type Session} from '@bthwani/api-client';

type Client=ReturnType<typeof productClient>;
type Receipt=Awaited<ReturnType<Client['operatorWalletChanges']>>[number];
type Props={client:Client;session:Session;onUnauthorized:()=>void;onForbidden:()=>void;walletOwner?:'customer'|'merchant'|'captain'};
type Intent={requestId:string;decision:'approve'|'reject';reason:string};
const statusLabels:Record<Receipt['status'],string>={pending:'بانتظار المراجعة',approved:'معتمد',rejected:'مرفوض'};
const hasControlCharacters=(value:string)=>Array.from(value).some(char=>char.charCodeAt(0)<32||char.charCodeAt(0)===127);
function readIntent(key:string):Intent|undefined{
 const raw=sessionStorage.getItem(key);
 if(!raw)return undefined;
 const value:unknown=JSON.parse(raw);
 if(!value||typeof value!=='object'||!('requestId' in value)||!isNonNilUuid(value.requestId)||
  !('decision' in value)||(value.decision!=='approve'&&value.decision!=='reject')||
  !('reason' in value)||typeof value.reason!=='string'||!value.reason.trim()||
  Array.from(value.reason).length>500||hasControlCharacters(value.reason))throw new Error('Invalid review checkpoint');
 return {requestId:value.requestId,decision:value.decision,reason:value.reason};
}

export function WalletChangeReviewPanel(props:Props){
 const {client,session,onUnauthorized,onForbidden,walletOwner:role='customer'}=props;
 const [verified,setVerified]=useState<{client:Client;session:Session;scope:string;personId:number}>();
 const [error,setError]=useState('');
 const [attempt,setAttempt]=useState(0);
 // biome-ignore lint/correctness/useExhaustiveDependencies: attempt retries account verification.
 useEffect(()=>{
  let current=true;setError('');
  void client.me(session).then(profile=>{
   const scope=client.context(session);
   if(!scope)throw new Error('Account scope unavailable');
   if(current)setVerified({client,session,scope,personId:profile.personId});
  }).catch((cause:unknown)=>{
   if(!current)return;
   setVerified(undefined);
   if(cause instanceof ServiceError&&cause.status===401)onUnauthorized();
   else if(cause instanceof ServiceError&&cause.status===403)onForbidden();
   else setError('تعذّر التحقق من حساب المشغل.');
  });
  return ()=>{current=false};
 },[client,session,attempt,onUnauthorized,onForbidden]);
 if(!verified||verified.client!==client||verified.session!==session){
  return error?<Alert type="warning" title={error} action={<Button onClick={()=>setAttempt(n=>n+1)}>إعادة التحقق</Button>}/>
   :<Alert type="info" title="جارٍ التحقق من الحساب…"/>;
 }
 return <ReviewQueue key={`${verified.scope}:${role}`} {...props} scope={verified.scope} personId={verified.personId}/>;
}

function ReviewQueue({client,session,onUnauthorized,personId,scope,walletOwner:role='customer'}:Props&{personId:number;scope:string}){
 const storageKey=`bthwani:operator-wallet-review:v1:${scope}${role==='customer'?'':`:${role}`}`;
 const [rows,setRows]=useState<Receipt[]>();
 const [error,setError]=useState('');
 const [notice,setNotice]=useState('');
 const [loading,setLoading]=useState(false);
 const [writing,setWriting]=useState(false);
 const [selected,setSelected]=useState<string>();
 const [decision,setDecision]=useState<'approve'|'reject'>('approve');
 const [reason,setReason]=useState('');
 const [verified,setVerified]=useState(false);
 const [intent,setIntent]=useState<Intent>();
 const [recovered,setRecovered]=useState<Receipt>();
 const [authorized,setAuthorized]=useState(false);
 const [storageReady,setStorageReady]=useState(false);
 const [checking,setChecking]=useState(false);
 const [discardable,setDiscardable]=useState(false);
 const sequence=useRef(0),inFlight=useRef(false);
 async function load(){
  const id=++sequence.current;
  setLoading(true);setError('');setRows(undefined);setAuthorized(false);
  try{
   const result=await (role==='merchant'?client.operatorMerchantWalletChanges(session):role==='captain'?client.operatorCaptainWalletChanges(session):client.operatorWalletChanges(session));
   if(sequence.current===id){setRows(result);setAuthorized(true);return result;}
  }catch(cause){
   if(sequence.current!==id)return;
   setAuthorized(false);
   if(cause instanceof ServiceError&&cause.status===401)onUnauthorized();
   else setError(cause instanceof ServiceError&&cause.status===403
    ?'ليس لهذا الحساب إذن مراجعة طلبات المحافظ.'
    :'تعذّر تحميل طلبات المحافظ. أعد المحاولة.');
  }finally{if(sequence.current===id)setLoading(false);}
 }
 function clearIntent(){
  sessionStorage.removeItem(storageKey);
  setIntent(undefined);
 }
 async function recover(command:Intent){
  const generation=sequence.current;
  setChecking(true);setRecovered(undefined);
  try{
   const result=await (role==='merchant'?client.operatorMerchantWalletChange(session,command.requestId):role==='captain'?client.operatorCaptainWalletChange(session,command.requestId):client.operatorWalletChange(session,command.requestId));
   if(sequence.current!==generation)return;
   setRecovered(result);
   if(result.status!=='pending'){
    setDiscardable(false);
    clearIntent();
    setSelected(undefined);setVerified(false);setReason('');
    const expected=command.decision==='approve'?'approved':'rejected';
    setNotice(result.status===expected&&result.reason===command.reason
     ?'تم التحقق من تسجيل القرار نفسه.'
     :'سُجّل قرار مختلف. راجع الحالة والسبب الظاهرين.');
   }else{
    setError('الطلب ما زال بانتظار المراجعة. يمكنك إعادة القرار نفسه بعد التحقق.');
   }
   return result;
  }catch(cause){
   if(sequence.current!==generation)return;
   setDiscardable(false);
   if(cause instanceof ServiceError&&cause.status===401){setRows(undefined);setAuthorized(false);onUnauthorized();return;}
   if(cause instanceof ServiceError&&cause.status===403){setRows(undefined);setAuthorized(false);}
   setError('تعذّر التحقق من نتيجة القرار. احتفظنا بالقرار نفسه حتى تتضح حالته.');
  }finally{if(sequence.current===generation)setChecking(false);}
 }
 async function refreshQueue(){
  const rows=await load();
  if(!rows)return;
  try{
   const saved=readIntent(storageKey);
   setStorageReady(true);setIntent(saved);
   if(saved)await recover(saved);
  }catch{setStorageReady(false);setError('تعذّر استعادة قرار المراجعة المحفوظ. تحقق من تخزين المتصفح.');}
 }
 // biome-ignore lint/correctness/useExhaustiveDependencies: the current account owns this queue.
 useEffect(()=>{
  void refreshQueue();
  return ()=>{sequence.current++};
 },[client,session,onUnauthorized,storageKey]);

 function select(row:Receipt){
  setSelected(row.requestId);setDecision('approve');setReason('');setVerified(false);setNotice('');setError('');setRecovered(undefined);
 }
 async function submit(retry?:Intent){
  if((!selected&&!retry)||inFlight.current||loading||!storageReady||!authorized)return;
  const trimmed=(retry?.reason??reason).trim();
  const choice=retry?.decision??decision;
  if(!trimmed||Array.from(trimmed).length>500||hasControlCharacters(trimmed)||(choice==='approve'&&!verified)){
   setError('أدخل سبب القرار وأكد التحقق من الملكية عند الاعتماد.');return;
  }
  const requestId=retry?.requestId??selected;
  if(!requestId)return;
  const command:Intent=retry??{requestId,decision:choice,reason:trimmed};
  const generation=sequence.current;
  let reviewAttempted=false;
  inFlight.current=true;setWriting(true);setError('');setNotice('');setDiscardable(false);
  try{
   // Verify the current account before submitting a protected decision.
   await client.me(session);
   if(client.context(session)!==scope)throw new ServiceError(401);
   if(sequence.current!==generation)return;
   sessionStorage.setItem(storageKey,JSON.stringify(command));
   setIntent(command);
   reviewAttempted=true;
   const result=await (role==='merchant'?client.reviewMerchantWalletChange(session,command):role==='captain'?client.reviewCaptainWalletChange(session,command):client.reviewWalletChange(session,command));
   if(sequence.current!==generation)return;
   setRows(current=>current?.map(row=>row.requestId===requestId?result:row));
   setRecovered(result);
   clearIntent();
   setSelected(undefined);setVerified(false);setReason('');
   setNotice('سُجّل قرار المراجعة.');
  }catch(cause){
   if(sequence.current!==generation)return;
   if(cause instanceof ServiceError&&cause.status===401){setRows(undefined);onUnauthorized();return;}
   try{
    const saved=readIntent(storageKey);
    if(saved){
     setIntent(saved);setSelected(undefined);setVerified(false);
     const result=await recover(saved);
     if(reviewAttempted&&result?.status==='pending'&&cause instanceof ServiceError&&[400,409].includes(cause.status)){
      setDiscardable(true);
      setError('رفضت الخدمة القرار ولم يُسجّل بعد. يمكنك ترك القرار المحفوظ ومراجعة الطلب من جديد.');
     }
    }
    else setError('تعذّر حفظ قرار المراجعة. لم يُرسل القرار.');
   }catch{setStorageReady(false);setError('تعذّر استعادة قرار المراجعة المحفوظ. تحقق من تخزين المتصفح.');}
  }finally{inFlight.current=false;setWriting(false);}
 }
 function discardRejectedIntent(){
  if(!discardable||recovered?.status!=='pending'||!intent||writing||checking)return;
  try{clearIntent();}
  catch{setError('تعذّر إزالة القرار المحفوظ من المتصفح.');return;}
  setDiscardable(false);setRecovered(undefined);setSelected(undefined);
  setVerified(false);setReason('');setError('');
  setNotice('أُزيل القرار المحفوظ. راجع الطلب قبل تسجيل قرار جديد.');
  void refreshQueue();
 }
 return <Card title={role==='merchant'?'مراجعة تغيير محافظ التجار التجريبية':role==='captain'?'مراجعة تغيير محافظ الكباتن التجريبية':'مراجعة تغيير محافظ العملاء التجريبية'}>
  <Space orientation="vertical" size="middle" style={{width:'100%'}}>
   <Typography.Text type="secondary">تحقق من ملكية المحفظة الجديدة عبر المزود قبل اعتماد التغيير. تبقى المحفظة الحالية معتمدة حتى اكتمال المراجعة.</Typography.Text>
   <Button disabled={loading||writing||checking} onClick={()=>{setSelected(undefined);setNotice('');void refreshQueue();}}>تحديث الطلبات</Button>
   {error&&<Alert type="warning" showIcon title={error}/>}
   {notice&&<Alert type="info" showIcon title={notice}/>}
   {authorized&&recovered&&<section aria-label="نتيجة مراجعة الطلب" aria-live="polite">
    <Typography.Title level={5}>نتيجة مراجعة الطلب</Typography.Title>
    <Typography.Text>المرجع {recovered.requestId}</Typography.Text>
    <Tag color={recovered.status==='approved'?'success':recovered.status==='rejected'?'error':'warning'}>{statusLabels[recovered.status]}</Tag>
    {recovered.reason&&<Typography.Paragraph>سبب القرار المسجل {recovered.reason}</Typography.Paragraph>}
   </section>}
   {authorized&&intent&&<Space orientation="vertical">
    <Typography.Text>قرار محفوظ للتحقق · {intent.requestId}</Typography.Text>
    <Typography.Text>{intent.decision==='approve'?'اعتماد':'رفض'} · {intent.reason}</Typography.Text>
    {recovered?.status==='pending'&&<>
     {intent.decision==='approve'&&<Checkbox checked={verified} disabled={writing||checking} onChange={e=>setVerified(e.target.checked)}>
      {role==='merchant'?'تحققت من ملكية التاجر للمحفظة لدى المزود':role==='captain'?'تحققت من ملكية الكابتن للمحفظة لدى المزود':'تحققت من ملكية العميل للمحفظة لدى المزود'}
     </Checkbox>}
     <Button type="primary" disabled={writing||checking||(intent.decision==='approve'&&!verified)}
      onClick={()=>void submit(intent)}>إعادة القرار نفسه</Button>
     {discardable&&<Button disabled={writing||checking} onClick={discardRejectedIntent}>ترك القرار المحفوظ ومراجعة الطلب</Button>}
    </>}
    <Button disabled={writing||checking} onClick={()=>void recover(intent)}>التحقق من نتيجة القرار</Button>
   </Space>}
   {loading&&<Typography.Text role="status">جارٍ تحميل الطلبات…</Typography.Text>}
   {rows?.length===0&&<Typography.Text type="secondary">لا توجد طلبات تغيير للعرض.</Typography.Text>}
   {rows?.map(row=><section key={row.requestId} aria-label={`طلب تغيير ${row.requestId}`}>
    <Typography.Title level={5}>{role==='merchant'&&'merchantId' in row?`طلب التاجر رقم ${String(row.merchantId)}`:role==='captain'?`طلب الكابتن رقم ${row.personId}`:`طلب الشخص رقم ${row.personId}`}</Typography.Title>
    <Tag color={row.status==='approved'?'success':row.status==='rejected'?'error':'warning'}>{statusLabels[row.status]}</Tag>
    <Descriptions size="small" column={1} items={[
     {key:'request',label:'مرجع الطلب',children:<span dir="ltr">{row.requestId}</span>},
     {key:'provider',label:'المزود',children:row.provider==='synthetic-a'?'التجريبي A':'التجريبي B'},
     {key:'wallet',label:'مرجع المحفظة الجديدة',children:<span dir="ltr">{row.walletReference}</span>},
     {key:'expected',label:'نسخة الاعتماد السابقة',children:row.expectedVersion},
     ...(row.version===null?[]:[{key:'version',label:'النسخة المعتمدة',children:row.version}]),
     ...(row.reason?[{key:'reason',label:'سبب القرار',children:row.reason}]:[]),
     ...(row.reviewedAt?[{key:'time',label:'وقت المراجعة',children:formatProductDateTime(row.reviewedAt)}]:[]),
    ]}/>
    {row.status==='pending'&&row.personId!==personId&&selected!==row.requestId&&
     <Button disabled={loading||writing||checking||!!intent||!storageReady} onClick={()=>select(row)}>مراجعة الطلب</Button>}
    {selected===row.requestId&&row.status==='pending'&&<Form layout="vertical" onFinish={()=>void submit()}>
     <Form.Item label="القرار">
      <Radio.Group value={decision} disabled={writing} onChange={e=>{setDecision(e.target.value);setVerified(false);}}>
       <Radio value="approve">اعتماد</Radio><Radio value="reject">رفض</Radio>
      </Radio.Group>
     </Form.Item>
     <Form.Item label="سبب القرار" htmlFor={`wallet-reason-${row.requestId}`} required>
      <Input.TextArea id={`wallet-reason-${row.requestId}`} value={reason} maxLength={500} disabled={writing}
       onChange={e=>setReason(e.target.value)}/>
     </Form.Item>
     {decision==='approve'&&<Form.Item>
      <Checkbox checked={verified} disabled={writing} onChange={e=>setVerified(e.target.checked)}>
       {role==='merchant'?'تحققت من ملكية التاجر للمحفظة لدى المزود':role==='captain'?'تحققت من ملكية الكابتن للمحفظة لدى المزود':'تحققت من ملكية العميل للمحفظة لدى المزود'}
      </Checkbox>
     </Form.Item>}
     <Space wrap>
      <Button type="primary" htmlType="submit" loading={writing}
       disabled={!reason.trim()||(decision==='approve'&&!verified)}>تأكيد القرار</Button>
      <Button disabled={writing} onClick={()=>{setSelected(undefined);setError('');}}>إلغاء</Button>
     </Space>
    </Form>}
   </section>)}
  </Space>
 </Card>;
}
