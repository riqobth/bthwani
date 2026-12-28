import {useEffect,useRef,useState} from 'react';
import {Alert,Button,Checkbox,Collapse,Descriptions,Divider,Input,Select,Space,Tag,Typography} from 'antd';
import {formatProductDateTime} from '@bthwani/ui/shared/product-date-time';
import {
 isDefiniteWriteRejection,ServiceError,validOrderMessageBody,
 type productClient,type Session,type ResponsibilityProposal,type SupportResponsibilityCommand,type SupportResponsibilityPage,type SupportResponsibilityEvidence,
} from '@bthwani/api-client';
import {useOperatorScopedAccess} from '../session/useOperatorScopedAccess';
import {MessageValidation} from './MessageValidation';

type Client=ReturnType<typeof productClient>;
const labels:Record<ResponsibilityProposal,string>={
 unresolved:'غير محسومة',store:'المتجر',captain:'الكابتن',platform:'المنصة',
};
const reasons:Record<string,string>={missing_item:'صنف مفقود',wrong_item:'صنف مختلف',damaged_item:'صنف تالف'};
const stages:Record<string,string>={withdrawn:'مسحوب',offered:'معروض',assigned:'مسند',authorized:'مصرح بالاستلام',picked_up:'استُلم للتوصيل',delivered:'تم التسليم'};
const conditions:Record<string,string>={damaged:'تالف',different_item:'صنف مختلف',apparently_intact:'سليم ظاهريًا',inconclusive:'غير حاسم'};
const statuses:Record<string,string>={pending:'قيد الانتظار',accepted:'مقبول',ready:'جاهز',completed:'مكتمل',cancelled:'ملغى',rejected:'مرفوض'};
const actions:Record<string,string>={request:'طلب توصيل',withdraw:'سحب الطلب',claim:'قبول المهمة',decline:'رفض المهمة',
 reoffer:'إعادة العرض',authorize:'تصريح الاستلام',pickup:'استلام للتوصيل',receive:'تسليم للعميل'};

function EvidenceView({evidence,itemId}:{evidence:SupportResponsibilityEvidence;itemId:number|null}){
 const {commerce,fulfillment,commission:terms}=evidence;
 return <div>
  <Descriptions bordered size="small" column={{xs:1,sm:2}} items={[
   {key:'scope',label:'نطاق المراجعة',children:itemId===null?'الطلب كاملًا':'الصنف #'+itemId},
   {key:'order',label:'حالة الطلب',children:<>{statuses[commerce.order.status]} · <bdi>#{commerce.order.id}</bdi> · إصدار {commerce.order.revision}</>},
   {key:'store',label:'المتجر',children:<bdi>#{commerce.order.storeId}</bdi>},
   {key:'method',label:'طريقة التسليم',children:commerce.order.method==='pickup'?'استلام من المتجر':commerce.order.method==='delivery'?'توصيل':'غير مسجلة'},
   {key:'source',label:'جهة التوصيل',children:commerce.order.source==='store'?'المتجر':commerce.order.source==='bthwani'?'بثواني':'غير مسجلة'},
   {key:'report',label:'بلاغ الطلب',children:commerce.report?<>{reasons[commerce.report.reason]} · {formatProductDateTime(commerce.report.submittedAt)} · {commerce.report.acknowledgedAt?'أُقرّ استلامه':'لم يُقرّ استلامه'}</>:'لا يوجد بلاغ مسجل'},
   {key:'custody',label:'حالة التوصيل',children:fulfillment.stage?<>{stages[fulfillment.stage]}{fulfillment.captainId!==null?<> · كابتن <bdi>#{fulfillment.captainId}</bdi></>:null}</>:'لا توجد عهدة توصيل مسجلة'},
   {key:'terms',label:'شروط العمولة المحفوظة',children:terms.source==='missing'?'غير متاحة':terms.source==='preview_agreement'?
    <>اتفاقية تجريبية · <bdi style={{overflowWrap:'anywhere'}}>{terms.agreementId}</bdi></>:
    terms.source==='preview_configured'?'إعداد تجريبي':'قيمة افتراضية تجريبية'},
  ]}/>
  <Typography.Paragraph type="secondary" style={{marginTop:12}}>سجل الحركة يوضح منفّذ الإجراء. إثبات الحيازة وحده لا يحدد سبب المشكلة. شروط العمولة التجريبية لا تثبت مسؤولية التكلفة.</Typography.Paragraph>
  {commerce.returns.length?<div>
   <Typography.Text strong>المرتجعات المسجلة</Typography.Text>
   <ul>{commerce.returns.map(r=><li key={r.itemId}>صنف <bdi>#{r.itemId}</bdi> · كمية {r.quantity} · {r.condition?conditions[r.condition]:'بانتظار الفحص'} · مستلم <bdi>#{r.receivedBy}</bdi> · {formatProductDateTime(r.receivedAt)}
    {r.inspectedBy&&r.inspectedAt?<> · فاحص <bdi>#{r.inspectedBy}</bdi> · {formatProductDateTime(r.inspectedAt)}</>:null}</li>)}</ul>
   {commerce.returnsTruncated?<Typography.Text type="warning">تظهر أول 50 نتيجة للمرتجعات.</Typography.Text>:null}
  </div>:<Typography.Text type="secondary">لا توجد مرتجعات مسجلة لهذا النطاق.</Typography.Text>}
  {fulfillment.events.length?<Collapse style={{marginTop:12}} items={[{key:'events',label:'سجل حركة التوصيل ('+fulfillment.events.length+')',children:<ul>
   {fulfillment.events.map(e=><li key={e.revision}>{actions[e.action]??e.action} · مشغل الإجراء <bdi>#{e.actorId}</bdi> · {formatProductDateTime(e.recordedAt)}</li>)}
  </ul>}]}/>:<div><Typography.Text type="secondary">لا توجد حركات توصيل مسجلة.</Typography.Text></div>}
  {fulfillment.eventsTruncated?<Typography.Text type="warning">تظهر أحدث 100 حركة فقط.</Typography.Text>:null}
 </div>;
}

export function ResponsibilityPanel({client,session,id,orderId,itemId,pending,onUnauthorized,onForbidden}:{
 client:Client;session:Session;id:number;orderId:number;itemId:number|null;
 pending:Map<number,SupportResponsibilityCommand>;onUnauthorized:()=>void;onForbidden:()=>void;
}){
 const [page,setPage]=useState<SupportResponsibilityPage>();
 const [before,setBefore]=useState<number>();
 const [back,setBack]=useState<(number|undefined)[]>([]);
 const [version,setVersion]=useState(0);
 const [command,setCommand]=useState(()=>pending.get(id));
 const [proposal,setProposal]=useState<ResponsibilityProposal>(()=>pending.get(id)?.proposal??'unresolved');
 const [reason,setReason]=useState(()=>pending.get(id)?.reason??'');
 const [referred,setReferred]=useState(()=>pending.get(id)?.referred??false);
 const [currentReferral,setCurrentReferral]=useState(false);
 const [error,setError]=useState('');
 const [notice,setNotice]=useState('');
 const [busy,setBusy]=useState(false);
 const writing=useRef(false);
 const initialized=useRef(false);
 const {handle:handleScopedError}=useOperatorScopedAccess(client,session,onUnauthorized,onForbidden);
 function auth(e:unknown){
  if(e instanceof ServiceError&&[401,403].includes(e.status)){
   setPage(undefined);handleScopedError(e);
   if(e.status===403)setError('لا تتوفر صلاحية مراجعة المسؤولية لهذا الحساب.');
   return true;
  }
  return false;
 }
 // biome-ignore lint/correctness/useExhaustiveDependencies: version requests a fresh evidence read.
 useEffect(()=>{
  let live=true;setPage(undefined);setError('');
  void client.supportResponsibility(session,id,before).then(p=>{
   if(!live)return;
   if(p.orderId!==orderId||p.itemId!==itemId){setError('تعذّر مطابقة أدلة الحالة.');return}
   if(before===undefined)setCurrentReferral(p.items[0]?.referred??false);
   if(!initialized.current){
    if(!pending.has(id))setReferred(p.items[0]?.referred??false);
    initialized.current=true;
   }
   setPage(p);
  }).catch(e=>{if(live&&!auth(e))setError('تعذّر تحميل الأدلة. أعد القراءة.')});
  return ()=>{live=false};
 },[client,session,id,orderId,itemId,before,version]);

 async function save(){
  if(writing.current||(!command&&!page))return;
  const text=reason.trim();
  if(!command&&!validOrderMessageBody(text))return;
  const intent=command??{
   requestId:crypto.randomUUID(),expectedRevision:page!.currentRevision,evidenceVersion:page!.evidenceVersion,
   proposal,reason:text,referred,
  };
  pending.set(id,intent);setCommand(intent);writing.current=true;setBusy(true);setNotice('');
  try{
   await client.recordSupportResponsibility(session,id,orderId,itemId,intent);
   pending.delete(id);setCommand(undefined);setReason('');setProposal('unresolved');setReferred(intent.referred);
   setBefore(undefined);setBack([]);setVersion(v=>v+1);setNotice('سُجّلت المراجعة الداخلية.');
  }catch(e){
   if(isDefiniteWriteRejection(e)){
    pending.delete(id);setCommand(undefined);setBefore(undefined);setBack([]);setVersion(v=>v+1);
    setNotice(e.status===409?'تغيّرت الأدلة أو المراجعة. راجع البيانات المحدّثة قبل الحفظ.':'تعذّر تسجيل المراجعة.');
    auth(e);
   }else setNotice('لم يتأكد الحفظ. أعد محاولة المراجعة نفسها.');
  }finally{writing.current=false;setBusy(false)}
 }
 return <section aria-labelledby={'responsibility-title-'+id}>
  <Divider/>
  <Typography.Title level={4} id={'responsibility-title-'+id}>مراجعة مسؤولية التكلفة</Typography.Title>
  <Typography.Paragraph type="secondary">مراجعة داخلية مستقلة عن حل العميل. الاقتراح لا ينشئ خصمًا أو تعويضًا.</Typography.Paragraph>
  <Space orientation="vertical" size="middle" style={{width:'100%'}}>
   <Space wrap>
    <Button disabled={busy} onClick={()=>setVersion(v=>v+1)}>تحديث الأدلة</Button>
    {back.length>0?<Button disabled={busy} onClick={()=>{setBefore(back.at(-1));setBack(v=>v.slice(0,-1))}}>الصفحة السابقة</Button>:null}
    {page?.more?<Button disabled={busy} onClick={()=>{setBack(v=>[...v,before]);setBefore(page.items.at(-1)?.revision)}}>مراجعات أقدم</Button>:null}
   </Space>
   {error?<Alert type="error" title={error}/>:null}
   {notice?<Typography.Text role="status">{notice}</Typography.Text>:null}
   {!page&&!error?<Typography.Text type="secondary" role="status">جارٍ تحميل الأدلة…</Typography.Text>:null}
   {page?<EvidenceView evidence={page.evidence} itemId={itemId}/>:null}
   {page||command?<div>
    <Typography.Title level={5}>تسجيل تقييم داخلي</Typography.Title>
    <Space orientation="vertical" size="small" style={{width:'100%'}}>
     <label htmlFor={'responsibility-proposal-'+id}>المسؤولية المقترحة</label>
     <Select id={'responsibility-proposal-'+id} value={proposal} disabled={busy||!!command} style={{width:'100%',maxWidth:360}}
      options={(Object.keys(labels) as ResponsibilityProposal[]).map(value=>({value,label:labels[value]}))} onChange={setProposal}/>
     <label htmlFor={'responsibility-reason-'+id}>سبب التقييم والأدلة</label>
     <Input.TextArea id={'responsibility-reason-'+id} value={reason} disabled={busy||!!command} onChange={e=>setReason(e.target.value)} autoSize={{minRows:2,maxRows:6}}/>
     <MessageValidation value={reason}/>
     <Checkbox checked={referred} disabled={busy||!!command} onChange={e=>setReferred(e.target.checked)}>إحالة للمراجعة المالية</Checkbox>
     {currentReferral?<Typography.Text type="secondary">إلغاء الاختيار في مراجعة جديدة يزيل الحالة من قائمة الإحالات.</Typography.Text>:null}
     <Button type="primary" loading={busy} disabled={!command&&(!page||!validOrderMessageBody(reason.trim()))} onClick={()=>void save()}>
      {command?'إعادة محاولة المراجعة':'حفظ المراجعة الداخلية'}
     </Button>
    </Space>
   </div>:null}
   {page&&page.items.length>0?<div>
    <Typography.Title level={5}>المراجعات السابقة</Typography.Title>
    {page.items.map(r=><div key={r.id} style={{marginBottom:12}}>
     <Space wrap><Tag>{labels[r.proposal]}</Tag>{r.referred?<Tag>محالة للمالية</Tag>:null}
      <Typography.Text type="secondary">مراجعة {r.revision} · مشغل <bdi>#{r.actorId}</bdi> · {formatProductDateTime(r.createdAt)}</Typography.Text>
     </Space>
     <div><Typography.Text>{r.reason}</Typography.Text></div>
     <Collapse size="small" items={[{key:'snapshot',label:'الأدلة المحفوظة لهذه المراجعة',children:
      <><EvidenceView evidence={r.evidence} itemId={itemId}/>
       <Typography.Text type="secondary" style={{overflowWrap:'anywhere'}}>مرجع الأدلة · <bdi>{r.evidenceVersion}</bdi></Typography.Text></>
     }]}/>
    </div>)}
   </div>:null}
  </Space>
 </section>;
}
