import {useCallback,useEffect,useState} from 'react';
import {Alert,Button,Card,Checkbox,InputNumber,Select,Space,Statistic,Typography,theme as antTheme} from 'antd';
import type {DeliveryStudyAction,DeliveryStudyPlan,DeliveryStudyScenarioResult,DeliveryStudyStore,ProductClient,Session} from '@bthwani/api-client';
import {OperatorWriteScope} from '../../session/OperatorWriteScope';
import {DeliveryStudyPlans} from './DeliveryStudyPlans';

type Props={client:ProductClient;session:Session};
type Estimate=DeliveryStudyScenarioResult['estimate'];

function ComparisonChart({plans,estimates}:{plans:DeliveryStudyPlan[];estimates:Estimate[]}){
 const {token}=antTheme.useToken();
 const count=Math.max(...plans.map(p=>p.deliveries));
 const values=estimates.flatMap(e=>[0,e.savingsAtZero,e.savingsAtCapacity,e.maximumCost]);
 const min=Math.min(...values),max=Math.max(...values);
 const x=(n:number)=>12+396*n/count;
 const y=(n:number)=>12+146*(max-n)/(max-min||1);
 return <Space orientation="vertical" style={{width:'100%'}}>
  <Typography.Text strong>توفير العميل وتكلفة المنصة حسب عدد التوصيلات</Typography.Text>
  <svg viewBox="0 0 420 170" role="img" aria-label="رسم توفير العميل وتكلفة المنصة"
   style={{width:'100%',maxHeight:240}}>
   <line x1="12" x2="408" y1={y(0)} y2={y(0)} stroke={token.colorBorder} strokeDasharray="4 4"/>
   {estimates.flatMap((e,i)=>{
    const plan=plans[i];
    if(!plan)return [];
    const color=i===0?token.colorPrimary:token.colorSuccess;
    const end=x(plan.deliveries);
    return [<polyline key={`${plan.id}-savings`} fill="none" stroke={color} strokeWidth="2.5"
     points={`12,${y(e.savingsAtZero)} ${end},${y(e.savingsAtCapacity)} 408,${y(e.savingsAtCapacity)}`}/>,
     <polyline key={`${plan.id}-cost`} fill="none" stroke={color} strokeWidth="2.5" strokeDasharray="6 4"
      points={`12,${y(0)} ${end},${y(e.maximumCost)} 408,${y(e.maximumCost)}`}/>];
   })}
  </svg>
  <Typography.Text type="secondary">المحور الأفقي عدد التوصيلات من 0 إلى {count}. الخطوط المتقطعة تمثل التكلفة، واللون يميز الخطة.</Typography.Text>
  <Space wrap>{plans.map((p,i)=><Typography.Text key={p.id} style={{color:i===0?token.colorPrimary:token.colorSuccess}}>{p.name}</Typography.Text>)}</Space>
 </Space>;
}

function DeliveryScenario({client,session,plan,plans,stores}:Props&{plan:DeliveryStudyPlan;plans:DeliveryStudyPlan[];stores:DeliveryStudyStore[]}){
 const [used,setUsed]=useState(3),[day,setDay]=useState(0),[actions,setActions]=useState<DeliveryStudyAction[]>([]);
 const [compare,setCompare]=useState<string>(),[result,setResult]=useState<DeliveryStudyScenarioResult>();
 const [comparison,setComparison]=useState<DeliveryStudyScenarioResult>(),[loading,setLoading]=useState(true),[busy,setBusy]=useState(false);
 const [consent,setConsent]=useState(false),[renewal,setRenewal]=useState(false),[renewConsent,setRenewConsent]=useState(false);
 const [eligible,setEligible]=useState(true),[store,setStore]=useState(stores[0]?.id??''),[subtotal,setSubtotal]=useState(500);
 const [error,setError]=useState('');
 const other=plans.find(p=>p.id===compare&&p.id!==plan.id);
 useEffect(()=>{
  let active=true;
  setLoading(true);setResult(undefined);setComparison(undefined);
  Promise.all([
   client.evaluateDeliveryStudy(session,{planId:plan.id,revision:plan.revision,used,actions}),
   other?client.evaluateDeliveryStudy(session,{planId:other.id,revision:other.revision,used,actions:[]}):Promise.resolve(undefined),
  ]).then(([primary,secondary])=>{if(active){setResult(primary);setComparison(secondary);}})
   .catch(()=>{if(active)setError('تعذر قراءة الدراسة. أعد تحميل الباقات وراجع الإصدار.');})
   .finally(()=>{if(active)setLoading(false);});
  return ()=>{active=false;};
 },[client,session,plan.id,plan.revision,other,used,actions]);
 async function act(action:DeliveryStudyAction){
  if(busy||loading||!result)return;
  setBusy(true);setError('');
  try{
   const next=[...actions,action];
   const response=await client.evaluateDeliveryStudy(session,{planId:plan.id,revision:plan.revision,used,actions:next});
   setActions(next);setResult(response);
  }catch{setError('الخطوة غير مؤهلة أو تغيرت شروط الخطة. راجع اليوم والمتجر والموافقة والإصدار.');}
  finally{setBusy(false);}
 }
 const estimate=result?.estimate,sub=result?.subscription,disabled=busy||loading||!result;
 return <Card title="تجربة دورة الاشتراك"><Space orientation="vertical" size="middle" style={{width:'100%'}}>
  <Typography.Paragraph>تستخدم الدراسة شروط الباقة المحفوظة نفسها. لا ينتج عن التجربة دفع أو توصيل فعلي.</Typography.Paragraph>
  <div><label htmlFor="delivery-used">عدد التوصيلات المتوقعة</label>{' '}<InputNumber id="delivery-used" min={0} max={1000} precision={0} value={used}
   disabled={busy} onChange={v=>{if(typeof v==='number'){setError('');setUsed(v);}}}/></div>
  <Select aria-label="مقارنة باقة أخرى" allowClear placeholder="مقارنة باقة أخرى" value={compare} disabled={busy}
   options={plans.filter(p=>p.id!==plan.id).map(p=>({value:p.id,label:p.name}))}
   onChange={value=>{setError('');setCompare(value);}}/>
  {estimate?<div style={{display:'grid',gridTemplateColumns:'repeat(auto-fit,minmax(150px,1fr))',gap:12}}>
   <Card size="small"><Statistic title="التوصيلات المشمولة" value={estimate.covered}/></Card>
   <Card size="small"><Statistic title="توفير العميل" value={estimate.savings}/></Card>
   <Card size="small"><Statistic title="هامش المنصة التقديري" value={estimate.margin}/></Card>
   <Card size="small"><Statistic title="أقصى تكلفة" value={estimate.maximumCost}/></Card>
   <Card size="small"><Statistic title="التعادل" value={estimate.breakEven??'غير ممكن'}/></Card>
  </div>:null}
  {estimate&&other&&comparison?<>
   <Typography.Text>{other.name} · التوفير {comparison.estimate.savings} · الهامش {comparison.estimate.margin}</Typography.Text>
   <ComparisonChart plans={[plan,other]} estimates={[estimate,comparison.estimate]}/>
  </>:null}
  {!sub?<>
   <Checkbox checked={consent} onChange={e=>setConsent(e.target.checked)}>أوافق على شروط الخطة التجريبية</Checkbox>
   <Checkbox checked={renewal} onChange={e=>setRenewal(e.target.checked)}>السماح بتجربة التجديد بعد المدة</Checkbox>
   <Button type="primary" disabled={disabled||!consent} onClick={()=>void act({kind:'start',day,consent,renewalConsent:renewal})}>بدء التجربة</Button>
  </>:<>
   <Typography.Text>اليوم {day} · {sub.cancelled?'الإلغاء مجدول':'نشط'} · {sub.orders.length} من {plan.deliveries} توصيلات</Typography.Text>
   <div><label htmlFor="delivery-day">يوم التجربة</label>{' '}<InputNumber id="delivery-day" min={0} max={36500} precision={0} value={day}
    disabled={busy} onChange={v=>{if(typeof v==='number'){setDay(v);setError('');}}}/></div>
   <Checkbox checked={eligible} onChange={e=>setEligible(e.target.checked)}>الطلب مؤهل لتوصيل المنصة</Checkbox>
   <Select aria-label="متجر الطلب" value={store} options={stores.map(s=>({value:s.id,label:s.name}))} onChange={setStore} disabled={busy}/>
   <div><label htmlFor="delivery-subtotal">قيمة الطلب</label>{' '}<InputNumber id="delivery-subtotal" min={0} max={1000000} precision={0} value={subtotal}
    disabled={busy} onChange={v=>{if(typeof v==='number')setSubtotal(v);}}/></div>
   <Space wrap>
    <Button disabled={disabled} onClick={()=>void act({kind:'use',day,orderId:`order-${sub.orders.length+1}`,storeId:store,subtotal,eligible})}>تجربة توصيل</Button>
    <Button disabled={disabled||!sub.orders.length} onClick={()=>{const last=sub.orders.at(-1);if(last)void act({kind:'use',day,orderId:last,storeId:store,subtotal,eligible});}}>إعادة الطلب الأخير</Button>
    <Button disabled={disabled} onClick={()=>void act({kind:'cancel',day})}>جدولة الإلغاء</Button>
    <Button disabled={busy} onClick={()=>setDay(sub.endsDay)}>الانتقال إلى نهاية المدة</Button>
   </Space>
   {!sub.cancelled&&sub.renewalConsent&&day>=sub.endsDay?<>
    <Checkbox checked={renewConsent} onChange={e=>setRenewConsent(e.target.checked)}>أؤكد شروط التجديد</Checkbox>
    <Button disabled={disabled||!renewConsent} onClick={()=>{void act({kind:'renew',day,consent:true});setRenewConsent(false);}}>تجربة التجديد</Button>
   </>:null}
  </>}
  {error?<Alert type="warning" title={error}/>:null}
  <Button disabled={busy} onClick={()=>{setActions([]);setDay(0);setConsent(false);setRenewal(false);setRenewConsent(false);setError('');}}>إعادة التجربة</Button>
 </Space></Card>;
}

export function DeliverySubscriptionStudy(props:Props&{onUnauthorized:()=>void;onForbidden:()=>void}){
 return <OperatorWriteScope {...props} active>{scope=><DeliverySubscriptionWorkspace {...props} scope={scope}/>}</OperatorWriteScope>;
}
function DeliverySubscriptionWorkspace({client,session,scope}:Props&{scope:string}){
 const [plans,setPlans]=useState<DeliveryStudyPlan[]>(),[stores,setStores]=useState<DeliveryStudyStore[]>([]);
 const [selected,setSelected]=useState<string>(),[error,setError]=useState(''),[notice,setNotice]=useState('');
 const load=useCallback(async()=>{
  const [p,s]=await Promise.all([client.operatorDeliveryStudyPlans(session),client.deliveryStudyStores(session)]);
  setPlans(p);setStores(s);setSelected(old=>p.some(x=>x.id===old)?old:p[0]?.id);setError('');
 },[client,session]);
 useEffect(()=>{let active=true;void load().catch(()=>{if(active)setError('تعذر تحميل الباقات التجريبية.');});return ()=>{active=false;};},[load]);
 const plan=plans?.find(p=>p.id===selected);
 return <section aria-label="اشتراكات التوصيل"><Space orientation="vertical" size="middle" style={{width:'100%'}}>
  <Alert type="info" showIcon title="دراسة اشتراك التوصيل" description="بيانات محلية افتراضية دون دفع أو تفعيل حقيقي."/>
  {error?<Alert type="warning" title={error}/>:null}
  {notice?<Alert type="success" title={notice}/>:null}
  {plans?<>
   <DeliveryStudyPlans scope={scope} client={client} session={session} plans={plans} stores={stores}
    onReload={()=>void load().catch(()=>setError('تعذر تحميل الباقات.'))}
    onSaved={saved=>{setPlans(old=>old?.map(p=>p.id===saved.id?saved:p));setNotice('حُفظت شروط الباقة التجريبية.');}}/>
   <Select aria-label="الباقة المراد دراستها" value={selected} options={plans.map(p=>({value:p.id,label:p.name}))} onChange={setSelected}/>
   {plan?<DeliveryScenario key={`${plan.id}:${plan.revision}`} client={client} session={session} plan={plan} plans={plans} stores={stores}/>:null}
  </>:<Typography.Text>جارٍ تحميل الباقات…</Typography.Text>}
 </Space></section>;
}
