import {useCallback,useEffect,useRef,useState} from 'react';
import {Alert,Button,Card,Input,Radio,Space,Tag,Typography} from 'antd';
import {isDefiniteWriteRejection,validOrderMessageBody,type ProductReportDecision,type ProductReportEntry,
 type ProductReportPage,type ProductReportSnapshot,type productClient,type Session} from '@bthwani/api-client';
import {formatProductDateTime} from '@bthwani/ui/shared/product-date-time';
import {useOperatorScopedAccess} from '../session/useOperatorScopedAccess';

type Client=ReturnType<typeof productClient>;
type Command={requestId:string;version:string;decision:ProductReportDecision;reason:string};
type Props={client:Client;session:Session;onUnauthorized:()=>void;onForbidden:()=>void;onEdit:(s:ProductReportSnapshot)=>Promise<void>};
function Snapshot({value}:{value:ProductReportSnapshot}){
 return <Typography.Text>{value.title} · {value.label} · {value.unit} · المنتج #{value.productId} · العرض #{value.offerId}
  {' · نسخة '+value.productRevision+'/'+value.offerRevision}{value.scopeStoreId!==null?' · خاص بالمتجر #'+value.scopeStoreId:''}</Typography.Text>;
}
function ReportCard({entry,client,session,pending,onChanged,onDenied,onEdit}:{entry:ProductReportEntry;client:Client;session:Session;
 pending:Map<number,Command>;onChanged:()=>void;onDenied:(e:unknown)=>boolean;onEdit:Props['onEdit']}){
 const saved=pending.get(entry.caseId);
 const [decision,setDecision]=useState<ProductReportDecision|undefined>(saved?.decision);
 const [reason,setReason]=useState(saved?.reason??'');
 const [uncertain,setUncertain]=useState(!!saved);
 const [busy,setBusy]=useState(false);
 const [notice,setNotice]=useState('');
 const working=useRef(false);
 async function submit(){
  if(working.current||!decision||!validOrderMessageBody(reason.trim()))return;
  const intent=pending.get(entry.caseId)??{requestId:crypto.randomUUID(),version:entry.version,decision,reason:reason.trim()};
  pending.set(entry.caseId,intent);setUncertain(true);working.current=true;setBusy(true);setNotice('');
  try{
   await client.reviewProductReport(session,entry.caseId,intent.requestId,intent.version,intent.decision,intent.reason);
   pending.delete(entry.caseId);setUncertain(false);setNotice('سُجّلت المراجعة.');onChanged();
  }catch(e){
   if(isDefiniteWriteRejection(e)){
    pending.delete(entry.caseId);setUncertain(false);
    if(onDenied(e))return;
    setNotice(e.status===409?'تغيرت البيانات أو سُجّلت مراجعة أخرى. حدّث البلاغ قبل اتخاذ قرار.':'تعذر حفظ المراجعة.');
    onChanged();
   }else setNotice('لم تتأكد نتيجة الحفظ. أعد المحاولة بالمرجع نفسه.');
  }finally{working.current=false;setBusy(false)}
 }
 async function edit(){
  if(!entry.current)return;
  setBusy(true);setNotice('');
  try{await onEdit(entry.current)}catch(e){if(!onDenied(e))setNotice('تعذر فتح المنتج الحالي. حدّث البلاغ وحاول مجددًا.')}
  finally{setBusy(false)}
 }
 return <Card size="small" title={'بلاغ #'+entry.caseId} extra={<Tag color={entry.review?'success':'warning'}>{entry.review?'تمت المراجعة':'بانتظار المراجعة'}</Tag>}>
  <Space orientation="vertical" style={{width:'100%'}} size="small">
   <Typography.Text type="secondary">{formatProductDateTime(entry.createdAt)}</Typography.Text>
   <Typography.Text strong>البيانات عند البلاغ</Typography.Text><Snapshot value={entry.report}/>
   <Typography.Text strong>وصف العميل</Typography.Text><Typography.Text>{entry.body}</Typography.Text>
   <Typography.Text strong>البيانات الحالية</Typography.Text>
   {entry.current?<Snapshot value={entry.current}/>:<Typography.Text type="warning">العرض غير موجود حاليًا.</Typography.Text>}
   {entry.review?<><Tag>{entry.review.decision==='confirmed'?'ثبت وجود خطأ':'لا يلزم تعديل'}</Tag>
    <Typography.Text>{entry.review.reason}</Typography.Text>
    <Typography.Text type="secondary">المراجع #{entry.review.actorId} · {formatProductDateTime(entry.review.createdAt)}</Typography.Text>
    {entry.review.decision==='confirmed'&&entry.current&&entry.current.scopeStoreId===null&&
     entry.current.productId===entry.report.productId&&entry.current.variantId===entry.report.variantId?
     <Button disabled={busy} onClick={()=>void edit()}>فتح محرر المنتج</Button>:null}
    {entry.review.decision==='confirmed'&&entry.current?.scopeStoreId!=null?
     <Typography.Text type="secondary">يُقدّم المتجر اقتراح تعديل المنتج الخاص به لمراجعة الكتالوج.</Typography.Text>:null}
   </>:<>
    <Radio.Group value={decision} disabled={busy||uncertain} onChange={e=>setDecision(e.target.value as ProductReportDecision)}>
     <Space wrap><Radio value="confirmed">ثبت وجود خطأ</Radio><Radio value="no_change">لا يلزم تعديل</Radio></Space>
    </Radio.Group>
    <Input.TextArea aria-label="سبب قرار المراجعة" value={reason} disabled={busy||uncertain} onChange={e=>setReason(e.target.value)} rows={2}/>
    <Typography.Text type="secondary">القرار داخلي ويحفظ البيانات التي راجعتها. تعديل المنتج يتم من محرر الكتالوج.</Typography.Text>
    <Button type="primary" loading={busy} disabled={!decision||!validOrderMessageBody(reason.trim())} onClick={()=>void submit()}>
     {uncertain?'إعادة محاولة الحفظ':'تسجيل المراجعة'}
    </Button>
   </>}
   {notice?<Alert type="info" title={notice} showIcon/>:null}
  </Space>
 </Card>;
}
export function ProductReportsPanel({client,session,onUnauthorized,onForbidden,onEdit}:Props){
 const {handle,capture}=useOperatorScopedAccess(client,session,onUnauthorized,onForbidden);
 const [page,setPage]=useState<ProductReportPage>();
 const [before,setBefore]=useState<number>();
 const [history,setHistory]=useState<(number|undefined)[]>([]);
 const [revision,setRevision]=useState(0);
 const [error,setError]=useState('');
 const [loading,setLoading]=useState(false);
 const generation=useRef(0);
 const pending=useRef(new Map<number,Command>());
 const changed=useCallback(()=>setRevision(v=>v+1),[]);
 const denied=useCallback((e:unknown)=>{
  if(handle(e)){generation.current++;setPage(undefined);pending.current.clear();setError('تعذّر التحقق من صلاحية الكتالوج.');return true}
  return false;
 },[handle]);
 // biome-ignore lint/correctness/useExhaustiveDependencies: revision requests a fresh server read.
 useEffect(()=>{
  const n=++generation.current,current=capture();setLoading(true);setError('');
  void client.operatorProductReports(session,before).then(data=>{
   if(n===generation.current&&current())setPage(data);
  },e=>{
   if(n===generation.current&&current()&&!denied(e)){setPage(undefined);setError('تعذر تحميل البلاغات.')}
  }).finally(()=>{if(n===generation.current&&current())setLoading(false)});
  return ()=>{generation.current++};
 },[client,session,before,revision,capture,denied]);
 return <Space orientation="vertical" style={{width:'100%'}} size="middle">
  <Space wrap><Button loading={loading} onClick={changed}>تحديث البلاغات</Button>
   {history.length?<Button disabled={loading} onClick={()=>{setPage(undefined);setBefore(history.at(-1));setHistory(v=>v.slice(0,-1))}}>الصفحة السابقة</Button>:null}
   {page?.more?<Button disabled={loading} onClick={()=>{const last=page.items.at(-1);if(last){setHistory(v=>[...v,before]);setBefore(last.caseId);setPage(undefined)}}}>الأقدم</Button>:null}
  </Space>
  {error?<Alert type="warning" title={error} showIcon/>:null}
  {page?.items.length===0?<Typography.Text type="secondary">لا توجد بلاغات في هذه الصفحة.</Typography.Text>:null}
  {page?.items.map(entry=><ReportCard key={entry.caseId} entry={entry} client={client} session={session} pending={pending.current}
   onChanged={changed} onDenied={denied} onEdit={onEdit}/>)}
 </Space>;
}
