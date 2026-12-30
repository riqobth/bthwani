import {useEffect,useRef,useState} from 'react';
import {Alert,Button,Card,Checkbox,InputNumber,Space} from 'antd';
import {ServiceError,type DeliveryStudyPlan,type DeliveryStudyStore,type ProductClient,type Session} from '@bthwani/api-client';

type Props={scope:string;client:ProductClient;session:Session;plans:DeliveryStudyPlan[];stores:DeliveryStudyStore[];
 onSaved:(plan:DeliveryStudyPlan)=>void;onReload:()=>void};

function PlanEditor({client,session,scope,plan,stores,onSaved,onReload}:Omit<Props,'plans'>&{plan:DeliveryStudyPlan}){
 const [draft,setDraft]=useState(plan),[busy,setBusy]=useState(false),[error,setError]=useState('');
 const [pending,setPending]=useState<{requestId:string;plan:DeliveryStudyPlan}>();
 const lock=useRef(false);
 const storageKey=`bthwani.operator.delivery-plan.v1.${scope}.${plan.id}`;
 useEffect(()=>{
  try{const raw=localStorage.getItem(storageKey);if(raw){const saved=JSON.parse(raw) as {requestId:string;plan:DeliveryStudyPlan};
   if(saved.plan.id!==plan.id||typeof saved.requestId!=='string')throw Error();setPending(saved)}}
  catch{setError('تعذر قراءة طلب الحفظ المحفوظ.')}
 },[storageKey,plan.id]);
 async function save(){
  if(lock.current)return;
  lock.current=true;setBusy(true);setError('');
  try{
   const command=pending??{requestId:crypto.randomUUID(),plan:draft};
   localStorage.setItem(storageKey,JSON.stringify(command));setPending(command);
   const saved=await client.updateDeliveryStudyPlan(session,command.plan,command.requestId);
   localStorage.removeItem(storageKey);setPending(undefined);onSaved(saved);onReload();
  }catch(e){
   if(e instanceof ServiceError&&[400,409].includes(e.status)){
    localStorage.removeItem(storageKey);setPending(undefined);setError('رُفض الحفظ. حدّث الباقات وراجع الإصدار الحالي.');
   }else setError('لم تتأكد النتيجة. أعد إرسال طلب الحفظ نفسه.');
  }finally{lock.current=false;setBusy(false);}
 }
 const fields=[['price','السعر بالوحدة الصغرى التجريبية YER',1000000,0],['deliveries','التوصيلات المشمولة',1000,1],
  ['days','المدة بالأيام',365,1],['minimum','الحد الأدنى للطلب بالوحدة الصغرى YER',1000000,0],
  ['fee','رسم التوصيل الافتراضي بالوحدة الصغرى YER',1000000,0],['cost','تكلفة التوصيل على المنصة بالوحدة الصغرى YER',1000000,0]] as const;
 return <Card size="small" title={plan.name}><Space orientation="vertical" style={{width:'100%'}}>
  {fields.map(([key,label,max,min])=><div key={key}><label htmlFor={`${plan.id}-${key}`}>{label}</label>{' '}
   <InputNumber id={`${plan.id}-${key}`} min={min} max={max} precision={0} value={draft[key]}
    onChange={value=>{if(typeof value==='number'&&Number.isSafeInteger(value)&&value>=min&&value<=max)
     setDraft(old=>({...old,[key]:value}));}}/></div>)}
  <fieldset><legend>المتاجر المشمولة</legend><Space wrap>{stores.map(store=>
   <Checkbox key={store.id} checked={draft.storeIds.includes(store.id)} onChange={event=>{
    const checked=event.target.checked;
    setDraft(old=>({...old,storeIds:checked?[...old.storeIds,store.id]:old.storeIds.filter(id=>id!==store.id)}));
   }}>{store.name}</Checkbox>)}</Space></fieldset>
  <Checkbox checked={draft.published} onChange={event=>setDraft(old=>({...old,published:event.target.checked}))}>منشورة للتجربة</Checkbox>
  {error?<Alert type="warning" title={error}/>:null}
  <Button type="primary" loading={busy} disabled={!draft.storeIds.length&&!pending} onClick={()=>void save()}>
   {pending?'إعادة إرسال طلب الحفظ':`حفظ ${plan.name}`}</Button>
 </Space></Card>;
}

export function DeliveryStudyPlans({scope,client,session,plans,stores,onSaved,onReload}:Props){
 return <Card title="الباقات التجريبية المشتركة"><Space orientation="vertical" style={{width:'100%'}}>
  <Alert type="info" title="محاكاة محلية" description="تظهر الباقات المنشورة في تطبيق العميل والتاجر. لا توجد دفعات حقيقية، وتُحفظ الإصدارات محليًا عند إعادة تشغيل API."/>
  {plans.map(plan=><PlanEditor key={`${plan.id}:${plan.revision}`} client={client} session={session}
   scope={scope} plan={plan} stores={stores} onSaved={onSaved} onReload={onReload}/>)}
  <Button onClick={onReload}>إعادة تحميل الباقات</Button>
 </Space></Card>;
}
