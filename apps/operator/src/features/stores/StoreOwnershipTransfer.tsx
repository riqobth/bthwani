import {useEffect,useState} from 'react';
import {Alert,Button,Form,Input,InputNumber,Modal,Space,Typography} from 'antd';
import {ServiceError,validStoreOwnershipTransferInput,validStoreOwnershipTransferProposalInput,
 type productClient,type Session,type StoreOwnershipTransferInput,type StoreOwnershipTransferProposal,
 type StoreOwnershipTransferProposalInput,type StoreOwnershipTransferReceipt,type StoreOwnershipTransferStatus} from '@bthwani/api-client';
import {OperatorWriteScope} from '../session/OperatorWriteScope';
import {useOperatorScopedAccess} from '../session/useOperatorScopedAccess';

type Client=ReturnType<typeof productClient>;
type Props={client:Client;session:Session;store:{id:number;name:string}|null;onClose:()=>void;onUnauthorized:()=>void;onForbidden:()=>void};
type Draft={toMerchantId?:number;fromVerificationRef:string;toVerificationRef:string;obligationsReviewRef:string;reason:string};
const empty=():Draft=>({fromVerificationRef:'',toVerificationRef:'',obligationsReviewRef:'',reason:''});
const labels={fromVerificationRef:'مرجع التحقق من المالك الحالي',toVerificationRef:'مرجع التحقق من المالك الجديد',obligationsReviewRef:'مرجع مراجعة الالتزامات'};

export function StoreOwnershipTransfer(props:Props){
 return <OperatorWriteScope client={props.client} session={props.session} active={!!props.store}
  onUnauthorized={props.onUnauthorized} onForbidden={props.onForbidden}>
  {scope=>props.store?<TransferEditor key={scope+':'+props.store.id} {...props} store={props.store} scope={scope}/>:null}
 </OperatorWriteScope>;
}
function TransferEditor({client,session,store,scope,onClose,onUnauthorized,onForbidden}:Omit<Props,'store'>&{store:{id:number;name:string};scope:string}){
 const {handle,capture}=useOperatorScopedAccess(client,session,onUnauthorized,onForbidden);
 const key='bthwani.store-transfer.'+scope+'.'+store.id;
 const [status,setStatus]=useState<StoreOwnershipTransferStatus>();
 const [proposal,setProposal]=useState<StoreOwnershipTransferProposal>();
 const [saved,setSaved]=useState<StoreOwnershipTransferProposalInput>();
 const [pending,setPending]=useState<StoreOwnershipTransferInput>();
 const [receipt,setReceipt]=useState<StoreOwnershipTransferReceipt>();
 const [draft,setDraft]=useState<Draft>(empty);
 const [review,setReview]=useState<StoreOwnershipTransferProposalInput>();
 const [busy,setBusy]=useState(false);
 const [error,setError]=useState('');
 const [conflict,setConflict]=useState(false);
 const [attempt,setAttempt]=useState(0);
 // biome-ignore lint/correctness/useExhaustiveDependencies: attempt explicitly refreshes the scoped state.
 useEffect(()=>{
  let active=true;const alive=capture();
  setStatus(undefined);setError('');setConflict(false);
  async function load(){
   try{
    const raw=localStorage.getItem(key);
    const value:unknown=raw?JSON.parse(raw):null;
    const p=typeof value==='object'&&value!==null&&'proposal' in value?value.proposal:null;
    const t=typeof value==='object'&&value!==null&&'transfer' in value?value.transfer:null;
    if(p!==null&&!validStoreOwnershipTransferProposalInput(p)||t!==null&&!validStoreOwnershipTransferInput(t))throw Error('Invalid checkpoint');
    if(!active||!alive())return;
    setSaved(p??undefined);setPending(t??undefined);setProposal(undefined);
    const s=await client.operatorStoreOwnershipTransfer(session,store.id);
    if(!active||!alive())return;
    setStatus(s);
    if(p){try{
     const v=await client.storeOwnershipTransferProposal(session,store.id,p.requestId);
     if(active&&alive())setProposal(v);
    }catch(e){if(!(e instanceof ServiceError&&e.status===404))throw e}}
   }catch(e){if(active&&alive()){handle(e);setError('تعذر تحميل حالة النقل. أعد التحقق.');}}
  }
  void load();return()=>{active=false};
 },[client,session,store.id,key,attempt,capture,handle]);
 function checkpoint(p?:StoreOwnershipTransferProposalInput,t?:StoreOwnershipTransferInput){
  try{if(p||t)localStorage.setItem(key,JSON.stringify({proposal:p??null,transfer:t??null}));else localStorage.removeItem(key);return true}
  catch{setError('تعذر حفظ مرجع المحاولة. لم يُرسل الطلب.');return false}
 }
 async function propose(p:StoreOwnershipTransferProposalInput){
  if(busy||!checkpoint(p))return;
  setSaved(p);setReview(undefined);setBusy(true);setError('');
  try{setProposal(await client.proposeStoreOwnershipTransfer(session,store.id,p));setDraft(empty());}
  catch(e){handle(e);setError('تحقق من حالة المقترح أو أعد إرسال المحاولة نفسها.');}
  finally{setBusy(false)}
 }
 async function prepare(){
  if(!status||saved||pending)return;
  setBusy(true);setError('');
  let obligations: Awaited<ReturnType<typeof client.storeOwnershipTransferObligations>>;
  try{obligations=await client.storeOwnershipTransferObligations(session,store.id)}
  catch(e){handle(e);setError('تعذر تحميل الالتزامات. أعد المراجعة.');return}
  finally{setBusy(false)}
  if(obligations.revision!==status.revision){setError('تغيرت الملكية. حدّث الحالة.');setAttempt(n=>n+1);return}
  const p={...draft,toMerchantId:draft.toMerchantId??0,requestId:crypto.randomUUID(),revision:status.revision,fromMerchantId:status.ownerMerchantId,
   obligationsSnapshot:obligations.obligationsSnapshot};
  if(!validStoreOwnershipTransferProposalInput(p)){setError('أدخل رقم التاجر ومراجع الأدلة والسبب.');return}
  setError('');setReview(p);
 }
 async function send(t:StoreOwnershipTransferInput){
  if(busy||!checkpoint(saved,t))return;
  setPending(t);setBusy(true);setError('');setConflict(false);
  try{
   setReceipt(await client.transferStoreOwnership(session,store.id,t));
   if(checkpoint()){setPending(undefined);setSaved(undefined);setProposal(undefined)}
   setAttempt(n=>n+1);
  }catch(e){handle(e);setConflict(e instanceof ServiceError&&e.status===409);
   setError('تحقق من الإيصال قبل إعادة المحاولة أو تحديث الحالة.');}
  finally{setBusy(false)}
 }
 async function recover(){
  if(!pending||busy)return;
  setBusy(true);setError('');
  try{
   const v=await client.storeOwnershipTransferReceipt(session,store.id,pending.requestId);
   if(v.fromMerchantId!==pending.fromMerchantId||v.toMerchantId!==pending.toMerchantId||
    Number(v.revision)!==Number(pending.revision)+1||v.reason!==pending.reason||
    v.fromVerificationRef!==pending.fromVerificationRef||v.toVerificationRef!==pending.toVerificationRef||
    v.fromConsentRef!==pending.fromConsentRef||v.toConsentRef!==pending.toConsentRef||
    v.obligationsReviewRef!==pending.obligationsReviewRef)throw new Error('Receipt mismatch');
   setReceipt(v);if(checkpoint()){setPending(undefined);setSaved(undefined);setProposal(undefined)}setAttempt(n=>n+1);
  }catch(e){handle(e);
   if(e instanceof ServiceError&&e.status===404&&conflict){
    if(checkpoint()){setPending(undefined);setSaved(undefined);setProposal(undefined);setConflict(false);setAttempt(n=>n+1)}
    setError('لم يُسجل النقل المتعارض. حدّث الحالة وأنشئ مقترحًا جديدًا.');
   }else setError('تعذر التحقق من الإيصال. أعد التحقق أو أعد إرسال المحاولة نفسها.');
  }finally{setBusy(false)}
 }
 function finalize(){
  if(!proposal?.fromConsentRef||!proposal.toConsentRef)return;
  const {requestId,revision,fromMerchantId,toMerchantId,fromVerificationRef,toVerificationRef,obligationsReviewRef,reason,fromConsentRef,toConsentRef}=proposal;
  const t={requestId,revision,fromMerchantId,toMerchantId,fromVerificationRef,toVerificationRef,obligationsReviewRef,reason,fromConsentRef,toConsentRef};
  if(validStoreOwnershipTransferInput(t))void send(t);
 }
 async function refreshProposal(){
  if(!saved||busy)return;
  setBusy(true);setError('');
  try{setProposal(await client.storeOwnershipTransferProposal(session,store.id,saved.requestId))}
  catch(e){handle(e);setError('تعذر تحميل المقترح.');}
  finally{setBusy(false)}
 }
 return <Modal open title={'نقل ملكية '+store.name} footer={null} onCancel={()=>{if(!busy)onClose()}} mask={{closable:false}} width={620}>
  <Space orientation="vertical" size="middle" style={{width:'100%'}}>
   {status?<Typography.Text>{'المالك الحالي #'+status.ownerMerchantId+' · الإصدار '+status.revision}</Typography.Text>:null}
   {status?.blockers.map(b=><Alert key={b} type="warning" title={b==='current_owner_unavailable'?'هوية المالك الحالي أو صلاحية المتجر غير متاحة.':b}/>)}
   {receipt?<Alert type="success" title={'تم نقل الملكية · '+receipt.requestId} description={'المالك الجديد #'+receipt.toMerchantId}/>:null}
   {error?<Alert type="warning" title={error}/>:null}
   {pending?<Space wrap><Button loading={busy} onClick={()=>void recover()}>استعادة الإيصال</Button>
    <Button disabled={busy} onClick={()=>void send(pending)}>إعادة إرسال المحاولة نفسها</Button></Space>:
    saved?<Space orientation="vertical">
     {proposal?<><Obligations snapshot={proposal.obligationsSnapshot}/><Alert type="info" title="موافقة الطرفين" description={'#'+proposal.fromMerchantId+' · '+(proposal.fromConsentRef?'وافق':'بانتظار الموافقة')+
       ' / #'+proposal.toMerchantId+' · '+(proposal.toConsentRef?'وافق':'بانتظار الموافقة')}/>
       <Button type="primary" disabled={busy||!proposal.fromConsentRef||!proposal.toConsentRef} onClick={finalize}>تأكيد نقل الملكية</Button>
       <Button disabled={busy} onClick={()=>void refreshProposal()}>تحديث الموافقات</Button></>:
      <Button disabled={busy} onClick={()=>void propose(saved)}>إعادة إرسال المقترح نفسه</Button>}
     <Button disabled={busy} onClick={()=>{if(checkpoint()){setSaved(undefined);setProposal(undefined);setAttempt(n=>n+1)}}}>إغلاق المقترح المحلي</Button>
    </Space>:status&&!status.blockers.length?<>
     <Form layout="vertical">
      <Form.Item label="رقم التاجر الجديد" htmlFor="transfer-merchant" required><InputNumber id="transfer-merchant" min={1} precision={0} value={draft.toMerchantId}
       onChange={v=>setDraft({...draft,toMerchantId:typeof v==='number'?v:undefined})}/></Form.Item>
      {(Object.keys(labels) as (keyof typeof labels)[]).map(field=><Form.Item key={field} label={labels[field]} htmlFor={'transfer-'+field} required>
       <Input id={'transfer-'+field} dir="ltr" value={draft[field]} onChange={e=>setDraft({...draft,[field]:e.target.value})}/></Form.Item>)}
      <Form.Item label="سبب النقل" htmlFor="transfer-reason" required><Input.TextArea id="transfer-reason" value={draft.reason} maxLength={500}
       onChange={e=>setDraft({...draft,reason:e.target.value})}/></Form.Item>
     </Form>
     {review?<Alert type="warning" title={'تأكيد التحقق والمراجعة للتاجر #'+review.toMerchantId}
      description={<><div>أؤكد أنني تحققت من الطرفين وراجعت الالتزامات بالمراجع المدخلة. يلزم قبول الطرفين قبل النقل.</div><Obligations snapshot={review.obligationsSnapshot}/></>}
      action={<Space wrap><Button type="primary" loading={busy} onClick={()=>void propose(review)}>إنشاء المقترح</Button>
       <Button onClick={()=>setReview(undefined)}>مراجعة البيانات</Button></Space>}/>:
      <Button type="primary" disabled={busy} onClick={()=>void prepare()}>مراجعة النقل</Button>}
    </>:null}
   {!status&&!busy?<Button onClick={()=>setAttempt(n=>n+1)}>إعادة التحقق</Button>:null}
  </Space>
 </Modal>;
}

function Obligations({snapshot}:{snapshot:string}){
 const data=JSON.parse(snapshot) as Record<string,Array<Record<string,unknown>>>;
 const labels:Record<string,string>={orders:'طلبات قائمة أو غير مسوّاة',merchantBalances:'أرصدة التاجر السابق بجميع متاجره',
  cashCustody:'عهد نقدية قائمة',unpaidInvoices:'فواتير غير مدفوعة'};
 return <Space orientation="vertical"><Typography.Text strong>الالتزامات وقت المراجعة</Typography.Text>
  {Object.entries(data).map(([name,rows])=><div key={name}><Typography.Text>{labels[name]??name} · {rows.length}</Typography.Text>
   {rows.map(row=><div key={JSON.stringify(row)}><Typography.Text>{Object.entries(row).map(([k,v])=>(fieldLabels[k]??k)+': '+String(v)).join(' · ')}</Typography.Text></div>)}</div>)}
 </Space>;
}
const fieldLabels:Record<string,string>={orderId:'الطلب',beneficiaryMerchantId:'المستفيد',status:'الحالة',currency:'العملة',
 totalMinor:'الإجمالي بالوحدة الصغرى',revision:'الإصدار',kind:'نوع الرصيد',balanceMinor:'الرصيد بالوحدة الصغرى',
 amountMinor:'المبلغ بالوحدة الصغرى',invoiceId:'الفاتورة',state:'الحالة'};
