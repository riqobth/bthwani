import {useNavigate,useSearchParams} from 'react-router';
import {useCallback,useEffect,useRef,useState} from 'react';
import {Alert,Button,Card,Empty,Popconfirm,Segmented,Space,Table,Tag,Typography} from 'antd';
import {OperatorIcon} from '../../ui/OperatorIcon';
import {ServiceError,formatMoney,type MarketingDays,type MarketingResults,type OperatorMarketingCampaign,type Session,type productClient} from '@bthwani/api-client';
import {PlatformOffersPanel} from './PlatformOffersPanel';
import {useOperatorScopedAccess} from '../session/useOperatorScopedAccess';

type Props={client:ReturnType<typeof productClient>;session:Session;onUnauthorized:()=>void;onForbidden:()=>void};
export function MarketingPanel({client,session,onUnauthorized,onForbidden,resultsOnly=false}:{resultsOnly?:boolean}&Props){
 const {handle:handleScopedError}=useOperatorScopedAccess(client,session,onUnauthorized,onForbidden);
 const navigate=useNavigate();
 const [params,setParams]=useSearchParams();
 const target=params.get('campaign');
 const state=params.get('state');
 const now=Date.now();
 const [rows,setRows]=useState<OperatorMarketingCampaign[]|null>(null);
 const [days,setDays]=useState<MarketingDays>(7),[results,setResults]=useState<MarketingResults|null>(null);
 const [namesError,setNamesError]=useState(false);
 const [error,setError]=useState(''),[loading,setLoading]=useState(false),[saving,setSaving]=useState(false);
 const [notice,setNotice]=useState('');
 const generation=useRef(0),lock=useRef(false);
 const failure=useCallback((e:unknown)=>{
  if(e instanceof ServiceError&&(e.status===401||e.status===403)){
   setRows(null);setResults(null);
   handleScopedError(e);
   if(e.status===403)setError('لا تتوفر صلاحية عرض بيانات التسويق لهذا الحساب.');
   return;
  }
  setError('تعذرت قراءة البيانات أو تأكيد التغيير. حدّث القائمة قبل المحاولة.');
 },[handleScopedError]);
 const load=useCallback(async()=>{
  const n=++generation.current;setLoading(true);setResults(null);setNamesError(false);setError('');setNotice('');
  try{
   const [cRes,rRes]=await Promise.allSettled([
    client.operatorCampaigns(session),
    resultsOnly?client.operatorMarketingResults(session,days):Promise.resolve(null),
   ]);
   if(n!==generation.current)return null;
   const authErr=[cRes,rRes].find(res=>res.status==='rejected'&&res.reason instanceof ServiceError&&(res.reason.status===401||res.reason.status===403));
   if(authErr&&authErr.status==='rejected'){setRows(null);setResults(null);failure(authErr.reason);return null}
   if(resultsOnly){
    if(cRes.status==='fulfilled')setRows(cRes.value);
    else{setRows(null);setNamesError(true)}
    if(rRes.status==='fulfilled')setResults(rRes.value);
    else{setResults(null);failure(rRes.reason)}
    return cRes.status==='fulfilled'?cRes.value:null;
   }
   if(cRes.status==='fulfilled'){setRows(cRes.value);setResults(null);return cRes.value}
   setRows(null);setResults(null);failure(cRes.reason);
  }finally{if(n===generation.current)setLoading(false)}
  return null;
 },[client,session,days,resultsOnly,failure]);
 useEffect(()=>{void load();return ()=>{generation.current++}},[load]);
 async function feature(c:OperatorMarketingCampaign){
  if(lock.current)return;
  lock.current=true;setSaving(true);
  const currentGeneration=generation.current;
  try{
   try{await client.featureCampaign(session,c.id,c.revision,!c.featured)}
   catch(e){
    if(currentGeneration!==generation.current)return;
    if(e instanceof ServiceError&&(e.status===401||e.status===403)){failure(e);return}
    const current=await load();
    if(current){
     const observed=current.find(row=>row.id===c.id);
     setNotice(observed?.featured===!c.featured
      ?'الحالة المطلوبة ظاهرة في القائمة المحدثة. لم نرسل تغييرًا آخر.'
      :'تعذر تأكيد التغيير. راجع الحالة المحدثة قبل المحاولة.');
    }
    return;
   }
   if(currentGeneration===generation.current)await load();
  }finally{lock.current=false;setSaving(false)}
 }
 return <>{!resultsOnly?<PlatformOffersPanel client={client} session={session} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>:null}<Card className={resultsOnly?'operator-marketing-results':undefined} title={resultsOnly?'أداء الحملات':'حملات المنصة'}>
  <Space orientation="vertical" size="middle" style={{width:'100%'}}>
   {resultsOnly?<div className="operator-results-toolbar">
    <div>
     <Typography.Text strong>الفترة</Typography.Text>
     <div><Typography.Text type="secondary">حسب تاريخ إنشاء الطلبات المكتملة</Typography.Text></div>
    </div>
    <Segmented aria-label="فترة نتائج التسويق" value={days} options={[{label:'آخر 7 أيام',value:7},{label:'آخر 30 يومًا',value:30}]} onChange={v=>setDays(v as MarketingDays)}/>
   </div>:<Typography.Text type="secondary">يمكن تمييز الحملات التي سمح أصحاب المتاجر بعرضها في المنصة. سحب الإذن يزيل التمييز.</Typography.Text>}
   {error?<Alert type="warning" showIcon title={error}/>:null}
   {namesError&&!error?<Alert type="warning" showIcon title="تعذّرت قراءة أسماء الحملات. تظهر الأرقام المتاحة بالمعرّفات."/>:null}
   {notice?<Alert type="info" showIcon title={notice}/>:null}
   {(target||state)&&!resultsOnly?<Button onClick={()=>setParams({})}>عرض كل الحملات</Button>:null}
   {!error&&(resultsOnly?<>
    {!loading&&results&&results.rows.length===0?<div className="operator-results-empty" role="status">
     <span className="operator-results-empty-icon"><OperatorIcon name="analytics" size={28}/></span>
     <Typography.Title level={4} style={{margin:0}}>لا توجد نتائج في هذه الفترة</Typography.Title>
     <Typography.Text type="secondary">تظهر هنا الطلبات المكتملة المرتبطة بكوبونات الحملات. جرّب فترة أطول أو راجع الحملات.</Typography.Text>
     <Button type="primary" onClick={()=>void navigate("/marketing-campaigns")}>عرض حملات المنصة</Button>
    </div>:<Table scroll={{x:960}} loading={loading} rowKey={r=>r.campaignId+'-'+r.currency} dataSource={results?.rows??[]} pagination={{pageSize:10,hideOnSinglePage:true}}
     columns={[
      {title:'الحملة والمتجر',render:(_,r)=><div className="operator-result-cell"><Typography.Text strong>{rows?.find(c=>c.id===r.campaignId)?.title??'#'+r.campaignId}</Typography.Text><Typography.Text type="secondary">{rows?.find(c=>c.id===r.campaignId)?.storeName??'—'}</Typography.Text></div>},
      {title:'الطلبات',render:(_,r)=><div className="operator-result-cell"><Typography.Text strong>{r.completedOrders} مكتمل</Typography.Text><Typography.Text type="secondary">{r.linkedOrders} مرتبط بالرابط</Typography.Text></div>},
      {title:'عملاء عائدون',dataIndex:'returningCustomers'},
      {title:'القيمة والخصم',render:(_,r)=><div className="operator-result-cell"><Typography.Text strong>{formatMoney(r.salesMinor,r.currency)}</Typography.Text><Typography.Text type="secondary">خصم {formatMoney(r.discountMinor,r.currency)}</Typography.Text></div>},
      {title:'التسويات',render:(_,r)=><div className="operator-result-cell"><Typography.Text>{r.settledOrders} مطابق · {formatMoney(r.settledMinor,r.currency)}</Typography.Text><Typography.Text type="secondary">{r.completedOrders-r.settledOrders} بلا تسوية</Typography.Text></div>},
      {title:'الاستردادات',render:(_,r)=><div className="operator-result-cell"><Typography.Text>{r.refundedOrders} مسجل</Typography.Text><Typography.Text type="secondary">{formatMoney(r.refundMinor,r.currency)}</Typography.Text></div>},
      {title:'صافي إيراد المنصة',render:(_,r)=>r.platformRevenueMinor===null?'غير متاح':formatMoney(r.platformRevenueMinor,r.currency)},
     ]}/>}
    <details className="operator-results-notes"><summary>كيف تُحسب النتائج؟</summary>
     <Typography.Paragraph type="secondary" style={{marginBlock:'8px 0'}}>ربط الرابط اختيار من العميل، ولا يثبت سبب الشراء. التسوية إجمالي الطلب المطابق قبل الاسترداد. إيراد المنصة صافي قيود العمولة والاسترداد لطلبات الكوبون. العميل العائد له طلب مكتمل سابق في المتجر.</Typography.Paragraph>
    </details>
   </>:<Table<OperatorMarketingCampaign> loading={loading} rowKey="id" dataSource={(rows??[]).filter(c=>{
    if(target&&String(c.id)!==target)return false;
    if(state==='active')return c.enabled&&Date.parse(c.startsAt)<=now&&now<Date.parse(c.endsAt);
    if(state==='scheduled')return c.enabled&&Date.parse(c.startsAt)>now;
    if(state==='ready')return c.eligibleNow&&!c.featured;
    if(state==='featured')return c.featured;
    return true;
   })} pagination={{pageSize:10}}
    locale={{emptyText:<Empty description="لا توجد حملات"/>}} columns={[
     {title:'الحملة',dataIndex:'title'},{title:'المتجر',dataIndex:'storeName'},
     {title:'الفترة',render:(_,r)=>[r.startsAt,r.endsAt].map(t=>new Intl.DateTimeFormat('ar',{timeZone:'Asia/Aden',dateStyle:'medium'}).format(new Date(t))).join(' – ')},
     {title:'ميزانية الحملة',render:(_,r)=>r.budgetCapMinor!==undefined&&r.budgetCurrency?
      <div className="operator-result-cell">
       <Typography.Text>{formatMoney(r.spentMinor,r.budgetCurrency)} من {formatMoney(r.budgetCapMinor,r.budgetCurrency)}</Typography.Text>
       {r.budgetExhaustedAt?<Typography.Text type="warning">توقفت لاستنفاد الميزانية</Typography.Text>:null}
      </div>:<Typography.Text type="secondary">بلا سقف محدد</Typography.Text>},
     {title:'الحالة',render:(_,r)=><Tag color={r.featured?'success':'default'}>{r.eligibleNow?(r.featured?'مميزة':'مؤهلة الآن'):r.platformOptIn?(r.featured?'مميزة مؤقتًا خارج العرض':'غير مؤهلة الآن'):'للمتجر فقط'}</Tag>},
     {title:'الظهور',render:(_,r)=><Popconfirm title={r.featured?'إزالة التمييز؟':'تمييز الحملة في المنصة؟'} okText="تأكيد" cancelText="إلغاء" onConfirm={()=>feature(r)}>
      <Button disabled={saving||!r.platformOptIn&&!r.featured}>{r.featured?'إزالة التمييز':'تمييز الحملة'}</Button>
     </Popconfirm>},
    ]}/>)}
   <Button aria-label={resultsOnly?'تحديث نتائج التسويق':'تحديث حملات المنصة'} loading={loading} disabled={saving} onClick={()=>void load()}>تحديث</Button>
  </Space>
 </Card></>;
}
