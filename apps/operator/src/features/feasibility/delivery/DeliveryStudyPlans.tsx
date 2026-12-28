import {useState} from 'react';
import {Alert,Button,Card,Checkbox,InputNumber,Space} from 'antd';
import type {DeliveryStudyPlan,DeliveryStudyStore,ProductClient,Session} from '@bthwani/api-client';

type Props={client:ProductClient;session:Session;plans:DeliveryStudyPlan[];stores:DeliveryStudyStore[];
 onSaved:(plan:DeliveryStudyPlan)=>void;onReload:()=>void};

function PlanEditor({client,session,plan,stores,onSaved}:Omit<Props,'plans'|'onReload'>&{plan:DeliveryStudyPlan}){
 const [draft,setDraft]=useState(plan),[busy,setBusy]=useState(false),[error,setError]=useState('');
 async function save(){
  if(busy)return;
  setBusy(true);setError('');
  try{onSaved(await client.updateDeliveryStudyPlan(session,draft));}
  catch{setError('تعذر تأكيد الحفظ. أعد تحميل الباقات وراجع الإصدار الحالي.');}
  finally{setBusy(false);}
 }
 const fields=[['price','السعر بالوحدات التجريبية',1000000,0],['deliveries','التوصيلات المشمولة',1000,1],
  ['days','المدة بالأيام',365,1],['minimum','الحد الأدنى للطلب',1000000,0],
  ['fee','رسم التوصيل المعتاد',1000000,0],['cost','تكلفة التوصيل على المنصة',1000000,0]] as const;
 return <Card size="small" title={plan.name}><Space orientation="vertical" style={{width:'100%'}}>
  {fields.map(([key,label,max,min])=><div key={key}><label htmlFor={plan.id+'-'+key}>{label}</label>{' '}
   <InputNumber id={plan.id+'-'+key} min={min} max={max} precision={0} value={draft[key]}
    onChange={value=>{if(typeof value==='number'&&Number.isSafeInteger(value)&&value>=min&&value<=max)
     setDraft(old=>({...old,[key]:value}));}}/></div>)}
  <fieldset><legend>المتاجر المشمولة</legend><Space wrap>{stores.map(store=>
   <Checkbox key={store.id} checked={draft.storeIds.includes(store.id)} onChange={event=>{
    const checked=event.target.checked;
    setDraft(old=>({...old,storeIds:checked?[...old.storeIds,store.id]:old.storeIds.filter(id=>id!==store.id)}));
   }}>{store.name}</Checkbox>)}</Space></fieldset>
  <Checkbox checked={draft.published} onChange={event=>setDraft(old=>({...old,published:event.target.checked}))}>منشورة للتجربة</Checkbox>
  {error?<Alert type="warning" title={error}/>:null}
  <Button type="primary" loading={busy} disabled={!draft.storeIds.length} onClick={()=>void save()}>حفظ {plan.name}</Button>
 </Space></Card>;
}

export function DeliveryStudyPlans({client,session,plans,stores,onSaved,onReload}:Props){
 return <Card title="الباقات التجريبية المشتركة"><Space orientation="vertical" style={{width:'100%'}}>
  <Alert type="info" title="محاكاة محلية" description="تظهر الباقات المنشورة في تطبيق العميل والتاجر. لا توجد دفعات حقيقية، وتُعاد البيانات الافتراضية عند إعادة تشغيل API."/>
  {plans.map(plan=><PlanEditor key={plan.id+':'+plan.revision} client={client} session={session}
   plan={plan} stores={stores} onSaved={onSaved}/>)}
  <Button onClick={onReload}>إعادة تحميل الباقات</Button>
 </Space></Card>;
}
