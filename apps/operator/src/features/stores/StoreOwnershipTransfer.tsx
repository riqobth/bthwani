import {useEffect,useState} from 'react';
import {Alert,Button,Form,Input,InputNumber,Modal,Space,Typography} from 'antd';
import {ServiceError,validStoreOwnershipTransferInput,type productClient,type Session,type StoreOwnershipTransferInput,type StoreOwnershipTransferReceipt,type StoreOwnershipTransferStatus} from '@bthwani/api-client';
import {OperatorWriteScope} from '../session/OperatorWriteScope';
import {useOperatorScopedAccess} from '../session/useOperatorScopedAccess';

type Client=ReturnType<typeof productClient>;
type Props={client:Client;session:Session;store:{id:number;name:string}|null;onClose:()=>void;onUnauthorized:()=>void;onForbidden:()=>void};
type Draft={toMerchantId?:number;reason:string};
const empty=():Draft=>({reason:''});

export function StoreOwnershipTransfer(props:Props){
 return <OperatorWriteScope client={props.client} session={props.session} active={!!props.store}
  onUnauthorized={props.onUnauthorized} onForbidden={props.onForbidden}>
  {scope=>props.store?<TransferEditor key={`${scope}:${props.store.id}`} {...props} store={props.store}/>:null}
 </OperatorWriteScope>;
}
function TransferEditor({client,session,store,onClose,onUnauthorized,onForbidden}:Omit<Props,'store'>&{store:{id:number;name:string}}){
 const {handle,capture}=useOperatorScopedAccess(client,session,onUnauthorized,onForbidden);
 const key=`bthwani.store-transfer.${store.id}`;
 const [status,setStatus]=useState<StoreOwnershipTransferStatus>();
 const [snapshot,setSnapshot]=useState('');
 const [draft,setDraft]=useState<Draft>(empty);
 const [confirmed,setConfirmed]=useState(false);
 const [receipt,setReceipt]=useState<StoreOwnershipTransferReceipt>();
 const [pending,setPending]=useState<StoreOwnershipTransferInput>();
 const [busy,setBusy]=useState(false);
 const [error,setError]=useState('');
 const [attempt,setAttempt]=useState(0);
 // biome-ignore lint/correctness/useExhaustiveDependencies: attempt explicitly refreshes the scoped state.
 useEffect(()=>{
  let active=true;const alive=capture();
  setStatus(undefined);setSnapshot('');setReceipt(undefined);setError('');
  async function load(){
   try{
    const [s,o]=await Promise.all([client.operatorStoreOwnershipTransfer(session,store.id),client.storeOwnershipTransferObligations(session,store.id)]);
    if(!active||!alive())return;
    setStatus(s);setSnapshot(o.obligationsSnapshot);
    const raw=localStorage.getItem(key);
    if(raw){const value:unknown=JSON.parse(raw);if(validStoreOwnershipTransferInput(value)&&value.fromMerchantId===s.ownerMerchantId)setPending(value);else localStorage.removeItem(key)}
   }catch(e){if(active&&alive()){handle(e);setError('تعذر تحميل حالة الملكية والالتزامات. أعد التحقق.')}}
  }
  void load();return()=>{active=false};
 },[client,session,store.id,key,attempt,capture,handle]);
 function savePending(value?:StoreOwnershipTransferInput){
  try{if(value)localStorage.setItem(key,JSON.stringify(value));else localStorage.removeItem(key);return true}
  catch{setError('تعذر حفظ المحاولة. لم يُرسل التغيير.');return false}
 }
 async function send(value:StoreOwnershipTransferInput){
  if(busy||!savePending(value))return;
  setPending(value);setBusy(true);setError('');
  try{setReceipt(await client.transferStoreOwnership(session,store.id,value));savePending();setPending(undefined);setDraft(empty());setConfirmed(false)}
  catch(e){handle(e);if(e instanceof ServiceError&&e.status===409){savePending();setPending(undefined);setAttempt(n=>n+1);setError('تغيرت الملكية أو الالتزامات. حدّثنا الحالة لتبدأ محاولة جديدة.')}else setError('لم يتأكد اكتمال التغيير. أعد المحاولة نفسها أو استعد الإيصال.')}
  finally{setBusy(false)}
 }
 async function submit(){
  if(!status||status.blockers.length||!draft.toMerchantId||!confirmed||busy)return;
  const value:StoreOwnershipTransferInput={requestId:crypto.randomUUID(),revision:status.revision,fromMerchantId:status.ownerMerchantId,
   toMerchantId:draft.toMerchantId,operatorConfirmed:true,obligationsSnapshot:snapshot,reason:draft.reason};
  if(!validStoreOwnershipTransferInput(value)){setError('أدخل حساب المالك الجديد وسببًا واضحًا، ثم أكد التحقق.');return}
  void send(value);
 }
 async function recover(){
  if(!pending||busy)return;
  setBusy(true);setError('');
  try{const r=await client.storeOwnershipTransferReceipt(session,store.id,pending.requestId);setReceipt(r);savePending();setPending(undefined)}
  catch(e){handle(e);if(e instanceof ServiceError&&e.status===404){savePending();setPending(undefined);setAttempt(n=>n+1);setError('لم يُسجل هذا التغيير. حدّثنا الحالة لتبدأ محاولة جديدة.')}else setError('لم يظهر إيصال لهذه المحاولة. يمكنك إعادة إرسالها بنفس البيانات.')}
  finally{setBusy(false)}
 }
 return <Modal open title={`تغيير مالك ${store.name}`} footer={null} onCancel={()=>{if(!busy)onClose()}} mask={{closable:false}} width={620}>
  <Space orientation="vertical" size="middle" style={{width:'100%'}}>
   {status?<Typography.Text>{`المالك الحالي #${status.ownerMerchantId} · الإصدار ${status.revision}`}</Typography.Text>:null}
   {status?.blockers.map(b=><Alert key={b} type="warning" title={b==='current_owner_unavailable'?'حساب المالك الحالي أو صلاحية المتجر غير متاح.':b}/>)}
   {receipt?<Alert type="success" title={`تم تغيير المالك · ${receipt.requestId}`} description={`المالك الجديد #${receipt.toMerchantId}`}/>:null}
   {error?<Alert type="warning" title={error}/>:null}
   {pending?<Space wrap><Button loading={busy} onClick={()=>void recover()}>استعادة النتيجة</Button><Button disabled={busy} onClick={()=>void send(pending)}>إعادة المحاولة نفسها</Button></Space>:null}
   {status&&!status.blockers.length&&!pending&&!receipt?<>
    <Form layout="vertical">
     <Form.Item label="حساب المالك الجديد" htmlFor="transfer-merchant" required><InputNumber id="transfer-merchant" min={1} precision={0} value={draft.toMerchantId}
      onChange={v=>setDraft({...draft,toMerchantId:typeof v==='number'?v:undefined})}/></Form.Item>
     <Form.Item label="سبب التغيير" htmlFor="transfer-reason" required><Input.TextArea id="transfer-reason" value={draft.reason} maxLength={500}
      onChange={e=>setDraft({...draft,reason:e.target.value})}/></Form.Item>
    </Form>
    {snapshot?<Obligations snapshot={snapshot}/>:null}
    <label style={{display:'flex',gap:8,alignItems:'flex-start'}}><input type="checkbox" checked={confirmed} onChange={e=>setConfirmed(e.target.checked)}/>
     <span>أؤكد أنني تحققت من الطرفين وموافقتهما وراجعت الالتزامات المعروضة.</span></label>
    <Button type="primary" loading={busy} disabled={!draft.toMerchantId||!draft.reason.trim()||!confirmed} onClick={()=>void submit()}>حفظ المالك الجديد</Button>
   </>:null}
   {!status&&!busy?<Button onClick={()=>setAttempt(n=>n+1)}>إعادة التحقق</Button>:null}
  </Space>
 </Modal>;
}
function Obligations({snapshot}:{snapshot:string}){
 const data=JSON.parse(snapshot) as Record<string,Array<Record<string,unknown>>>;
 const labels:Record<string,string>={orders:'طلبات قائمة أو غير مسوّاة',merchantBalances:'أرصدة التاجر السابق بجميع متاجره',cashCustody:'عهد نقدية قائمة',unpaidInvoices:'فواتير غير مدفوعة'};
 return <Space orientation="vertical"><Typography.Text strong>الالتزامات الحالية</Typography.Text>
  {Object.entries(data).map(([name,rows])=><div key={name}><Typography.Text>{labels[name]??name} · {rows.length}</Typography.Text></div>)}
 </Space>;
}
