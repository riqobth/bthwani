import {useCallback,useEffect,useMemo,useState} from 'react';
import {Alert,Button,Card,Checkbox,InputNumber,Space,Typography} from 'antd';
import {deliveryStudyRequest,type DeliveryStudyPlan,type Session} from '@bthwani/api-client';

export function DeliveryStudyPlans({session}:{session:Session}){
 const api=useMemo(()=>deliveryStudyRequest(session),[session]);
 const [plans,setPlans]=useState<DeliveryStudyPlan[]|null>(null);
 const [error,setError]=useState(''),[busy,setBusy]=useState(false);
 const load=useCallback(async()=>{setPlans(await api.plans(true))},[api]);
 useEffect(()=>{let live=true;void load().catch(()=>{if(live)setError('تعذر تحميل الباقات التجريبية.')});return ()=>{live=false}},[load]);
 async function save(p:DeliveryStudyPlan){
  if(busy)return;
  setBusy(true);setError('');
  try{await api.update(p);await load()}
  catch(e){setError(e instanceof Error?e.message:'تعذر تأكيد الحفظ. حدّث البيانات.');}
  finally{setBusy(false)}
 }
 function edit(id:string,patch:Partial<DeliveryStudyPlan>){
  setPlans(old=>old?.map(p=>p.id===id?{...p,...patch}:p)??null);
 }
 return <Card title="الباقات التجريبية المشتركة">
  <Space orientation="vertical" style={{width:'100%'}}>
   <Alert type="info" title="محاكاة محلية" description="تظهر الباقات المنشورة في تطبيق العميل والتاجر. لا توجد دفعات حقيقية، وتُعاد البيانات الافتراضية عند إعادة تشغيل API."/>
   {error?<Alert type="warning" title={error}/>:null}
   {!plans?<Typography.Text>جارٍ تحميل الباقات…</Typography.Text>:plans.map(p=><Card key={p.id} size="small" title={p.name}>
    <Space orientation="vertical" style={{width:'100%'}}>
     {([['price','السعر بالوحدات التجريبية',1000000,0],['deliveries','التوصيلات المشمولة',1000,1],
       ['days','المدة بالأيام',365,1],['minimum','الحد الأدنى للطلب',1000000,0]] as const).map(([key,label,max,min])=>
       <div key={key}><label htmlFor={p.id+'-'+key}>{label}</label> <InputNumber id={p.id+'-'+key} min={min} max={max} precision={0} value={p[key]}
        onChange={v=>{if(typeof v==='number'&&Number.isSafeInteger(v)&&v>=min&&v<=max)edit(p.id,{[key]:v})}}/></div>)}
     <Checkbox checked={p.published} onChange={e=>edit(p.id,{published:e.target.checked})}>منشورة للتجربة</Checkbox>
     <Button type="primary" loading={busy} onClick={()=>void save(p)}>حفظ {p.name}</Button>
    </Space>
   </Card>)}
   <Button disabled={busy} onClick={()=>{setError('');void load().catch(()=>setError('تعذر تحديث الباقات.'))}}>إعادة تحميل الباقات</Button>
  </Space>
 </Card>;
}
