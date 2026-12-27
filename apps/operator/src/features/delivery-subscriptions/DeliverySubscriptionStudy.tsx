import {useState} from 'react';
import type {Session} from '@bthwani/api-client';
import {Alert,Button,Card,Checkbox,Select,Space,Statistic,Typography,theme as antTheme} from 'antd';
import {Field,NumberField,attempt,grid,units} from '../../ui/StudyFields';
import {
 cancelDeliveryPlan,deliveryBreakEven,estimateDelivery,renewDeliveryPlan,startDeliveryPlan,useDeliveryPlan as consumeDeliveryPlan,
} from './delivery-study';
import {DeliveryStudyPlans} from './DeliveryStudyPlans';

const initialDelivery = { price: 1200, fee: 400, cost: 250, included: 4, used: 3, durationDays: 30, minimumSubtotal: 0 };
const studyStores = [
  { id: 'restaurant-1', label: 'مطعم تجريبي ١' },
  { id: 'restaurant-2', label: 'مطعم تجريبي ٢' },
  { id: 'store-1', label: 'متجر تجريبي ١' },
];
function DeliveryChart({first,second}:{first:typeof initialDelivery;second:typeof initialDelivery}){
  const {token}=antTheme.useToken();
  const count=Math.max(first.included,second.included);
  const estimates=[first,second].map(plan=>Array.from({length:count+1},(_,used)=>estimateDelivery({...plan,used})));
  const series=estimates.flatMap((values,index)=>[
    {id:index===0?'first-savings':'second-savings',color:index===0?token.colorPrimary:token.colorSuccess,
      label:index===0?'توفير الخطة الأولى':'توفير الخطة الثانية',dashed:false,values:values.map(v=>v.savings)},
    {id:index===0?'first-cost':'second-cost',color:index===0?token.colorPrimary:token.colorSuccess,
      label:index===0?'تكلفة الخطة الأولى':'تكلفة الخطة الثانية',dashed:true,values:values.map(v=>v.covered*(index===0?first.cost:second.cost))},
  ]);
  const all=series.flatMap(s=>s.values);
  const min=Math.min(0,...all),max=Math.max(0,...all);
  const x=(n:number)=>12+396*n/count;
  const y=(n:number)=>12+146*(max-n)/(max-min||1);
  return <Space orientation="vertical" style={{width:'100%'}}>
    <Typography.Text strong>توفير العميل وتكلفة المنصة حسب عدد التوصيلات</Typography.Text>
    <svg viewBox="0 0 420 170" role="img" aria-label="رسم صافي التوفير وتكلفة المنصة للخطة الأولى والثانية"
      style={{width:'100%',maxHeight:240}}>
      <line x1="12" x2="408" y1={y(0)} y2={y(0)} stroke={token.colorBorder} strokeDasharray="4 4"/>
      {series.map(s=><polyline key={s.id} fill="none" stroke={s.color} strokeWidth="2.5" strokeDasharray={s.dashed?'6 4':undefined}
        points={s.values.map((value,n)=>`${x(n)},${y(value)}`).join(' ')}/>)}
    </svg>
    <Typography.Text type="secondary">المحور الأفقي عدد التوصيلات من 0 إلى {count}، وخط الصفر يحدد التعادل. الخطوط المتقطعة تمثل التكلفة.</Typography.Text>
    <Space wrap>{series.map(s=><Typography.Text key={s.id}>
      <span style={{display:'inline-block',width:16,borderTop:`3px ${s.dashed?'dashed':'solid'} ${s.color}`,marginInlineEnd:6}}/>
      {s.label}
    </Typography.Text>)}</Space>
  </Space>;
}
function DeliveryStudy() {
  const [input, setInput] = useState(initialDelivery);
  const [comparison, setComparison] = useState(false);
  const [alternative, setAlternative] = useState({price:1800,included:6});
  const [stores, setStores] = useState<string[]>(['restaurant-1', 'store-1']);
  const [subscription, setSubscription] = useState<ReturnType<typeof startDeliveryPlan> | null>(null);
  const [consent, setConsent] = useState(false);
  const [renewalConsent, setRenewalConsent] = useState(false);
  const [renewalConfirmed, setRenewalConfirmed] = useState(false);
  const [eligible, setEligible] = useState(true);
  const [orderStore, setOrderStore] = useState('restaurant-1');
  const [subtotal, setSubtotal] = useState(500);
  const [preview, setPreview] = useState(false);
  const [day, setDay] = useState(0);
  const [error, setError] = useState('');
  const result = input.included > 0 ? estimateDelivery(input) : null;
  const fields: [keyof typeof input, string, number][] = [
    ['price', 'سعر الخطة التجريبي', 1_000_000], ['fee', 'رسم التوصيل المعتاد', 1_000_000],
    ['cost', 'تكلفة التوصيل على المنصة', 1_000_000], ['included', 'التوصيلات المشمولة', 1000],
    ['used', 'التوصيلات المطلوبة خلال المدة', 1000], ['durationDays', 'مدة الخطة بالأيام', 365],
    ['minimumSubtotal', 'الحد الأدنى لقيمة الطلب', 1_000_000],
  ];
  const validPlan = !!result && input.durationDays > 0 && stores.length > 0;
  function changePlan(action: () => void) {
    action(); setConsent(false); setRenewalConsent(false);
  }
  function update(action: () => ReturnType<typeof startDeliveryPlan>) {
    attempt(action, setSubscription, setError);
  }
  return <Space orientation="vertical" size="middle" style={{ width: '100%' }}>
    <Typography.Paragraph>قارن خطة اختيارية لتوصيل طلبات متاجر محددة عبر المنصة. تبقى الطلبات غير المشمولة برسومها المعتادة. القيم والمتاجر هنا تجريبية.</Typography.Paragraph>
    <div style={{...grid, gridTemplateColumns:'repeat(auto-fit, minmax(min(100%, 240px), 1fr))'}}>{fields.map(([key, label, max]) => <NumberField key={key} id={'delivery-' + key}
      label={label} max={max} value={input[key]} onChange={value => changePlan(() => setInput(old => ({ ...old, [key]: value })))} />)}</div>
    <fieldset style={{ border: 0, padding: 0, margin: 0 }}>
      <legend>المتاجر المشمولة في التجربة</legend>
      <Space wrap>{studyStores.map(store => <Checkbox key={store.id} checked={stores.includes(store.id)}
        onChange={event => {
          const checked = event.target.checked;
          changePlan(() => setStores(old => checked ? [...old, store.id] : old.filter(id => id !== store.id)));
        }}>{store.label}</Checkbox>)}</Space>
    </fieldset>
    {input.durationDays===0||!stores.length?<Alert type="warning" showIcon
      title="حدد مدة موجبة ومتجرًا واحدًا على الأقل لبدء التجربة."/>:null}
    {result ? <div style={grid}>
      <Card size="small"><Statistic title="التوصيلات المشمولة فعليًا" value={result.covered} /></Card>
      <Card size="small"><Statistic title={'توفير العميل (' + units + ')'} value={result.savings} /></Card>
      <Card size="small"><Statistic title={'هامش المنصة التقديري (' + units + ')'} value={result.margin} /></Card>
      <Card size="small"><Statistic title={'أقصى تكلفة للخطة (' + units + ')'} value={result.maximumCost} /></Card>
    </div> : <Alert type="warning" title="أدخل عددًا موجبًا للتوصيلات المشمولة" />}
    <Button aria-expanded={comparison} onClick={()=>setComparison(value=>!value)}>
      {comparison?'إغلاق المقارنة':'مقارنة خطة تجريبية ثانية'}
    </Button>
    {comparison&&result?<Card size="small" title="مقارنة الخطط">
      <Space orientation="vertical" style={{width:'100%'}}>
        <Typography.Text>تستخدم الخطتان الرسم والتكلفة والمدة والطلب المتوقع نفسها.</Typography.Text>
        <div style={grid}>
          <NumberField label="سعر الخطة الثانية" id="alternative-price" value={alternative.price} max={1_000_000}
            onChange={price=>setAlternative(old=>({...old,price}))}/>
          <NumberField label="توصيلات الخطة الثانية" id="alternative-included" value={alternative.included} max={1000}
            onChange={included=>setAlternative(old=>({...old,included}))}/>
        </div>
        {alternative.included>0?([['الخطة الأولى',input],['الخطة الثانية',{...input,...alternative}]] as const).map(([label,plan])=>{
          const estimate=estimateDelivery(plan);
          const threshold=deliveryBreakEven(plan.price,plan.fee,plan.included);
          return <Card key={label} size="small" title={label}>
            <Typography.Text>التعادل للعميل {threshold===null?'غير ممكن ضمن الحد':threshold+' توصيلات'}</Typography.Text><br/>
            <Typography.Text>صافي التوفير {estimate.savings} · هامش المنصة {estimate.margin} · أقصى تكلفة {estimate.maximumCost} ({units})</Typography.Text>
          </Card>;
        }):<Alert type="warning" title="أدخل عددًا موجبًا لتوصيلات الخطة الثانية"/>}
        {alternative.included>0?<DeliveryChart first={input} second={{...input,...alternative}}/>:null}
      </Space>
    </Card>:null}
    <Space wrap>
      <Button onClick={() => changePlan(() => { setInput(initialDelivery); setStores(['restaurant-1', 'store-1']); })}>إعادة القيم المقترحة</Button>
      <Button aria-expanded={preview} onClick={() => setPreview(value => !value)}>{preview ? 'إغلاق معاينة العميل' : 'معاينة صفحة العميل'}</Button>
    </Space>
    {preview ? <Card size="small" title="معاينة صفحة العميل" >
      <Space orientation="vertical" size="small">
        <Alert type="info" title="معاينة داخلية فقط" description="هذه الخطة غير منشورة ولا يمكن الاشتراك بها." />
        <Typography.Title level={4} style={{ margin: 0 }}>اشتراك التوصيل</Typography.Title>
        <Typography.Text>{input.included} توصيلات خلال {input.durationDays} يومًا · {units} {input.price}</Typography.Text>
        <Typography.Text>الحد الأدنى للطلب {input.minimumSubtotal} {units}</Typography.Text>
        <Typography.Text>المتاجر المشمولة في المعاينة</Typography.Text>
        {stores.length ? <ul>{studyStores.filter(store => stores.includes(store.id)).map(store => <li key={store.id}>{store.label}</li>)}</ul>
          : <Typography.Text type="secondary">لم تُحدد متاجر.</Typography.Text>}
        <Typography.Text type="secondary">{renewalConsent
          ? 'التجديد في التجربة يحتاج تأكيد الشروط عند نهاية المدة.'
          : 'تنتهي الخطة التجريبية عند نهاية المدة دون تجديد.'}</Typography.Text>
      </Space>
    </Card> : null}
    <Card size="small" title="تجربة دورة الاشتراك">
      <Space orientation="vertical" size="middle" style={{ width: '100%' }}>
        <Typography.Text>تُحفظ شروط الخطة عند بدء التجربة. الإلغاء يوقف التجديد عند نهاية المدة.</Typography.Text>
        {!subscription ? <>
          <Checkbox checked={consent} onChange={event => setConsent(event.target.checked)}>أوافق على شروط الخطة التجريبية</Checkbox>
          <Checkbox checked={renewalConsent} onChange={event => setRenewalConsent(event.target.checked)}>السماح بتجربة التجديد عند انتهاء المدة</Checkbox>
          <Button type="primary" disabled={!consent || !validPlan}
            onClick={() => update(() => startDeliveryPlan({ ...input, storeIds: stores }, consent, day, renewalConsent))}>بدء الاشتراك التجريبي</Button>
        </> : <>
          <Typography.Text>اليوم {day} · {subscription.state === 'active' ? 'نشط' : 'الإلغاء مجدول'} ·
            {' '}{subscription.orders.length} من {subscription.plan.included} توصيلات</Typography.Text>
          <Checkbox checked={eligible} onChange={event => setEligible(event.target.checked)}>الطلب مؤهل لتوصيل المنصة</Checkbox>
          <Field label="متجر الطلب التجريبي" id="delivery-order-store">
            <Select id="delivery-order-store" value={orderStore} onChange={setOrderStore}
              options={studyStores.map(store => ({ value: store.id, label: store.label }))} style={{ width: '100%' }} />
          </Field>
          <NumberField label="قيمة الطلب التجريبي" id="delivery-order-subtotal" value={subtotal} max={1_000_000} onChange={setSubtotal} />
          {day >= subscription.endsDay && subscription.state === 'active' && subscription.renewalConsent ? <>
            <Checkbox checked={renewalConfirmed} onChange={event => setRenewalConfirmed(event.target.checked)}>أؤكد شروط التجديد التجريبي</Checkbox>
            <Button disabled={!renewalConfirmed} onClick={() => {
              update(() => renewDeliveryPlan(subscription, day, renewalConfirmed)); setRenewalConfirmed(false);
            }}>تجربة التجديد</Button>
          </> : null}
          <Space wrap>
            <Button onClick={() => update(() => consumeDeliveryPlan(subscription, `order-${subscription.orders.length + 1}`, day, eligible,
              { storeId: orderStore, subtotal }))}>
              تجربة توصيل طلب
            </Button>
            <Button disabled={!subscription.orders.length}
              onClick={() => {
                const last = subscription.orders.at(-1);
                if (last) update(() => consumeDeliveryPlan(subscription, last, day, eligible, { storeId: orderStore, subtotal }));
              }}>
              إعادة إرسال الطلب الأخير
            </Button>
            <Button onClick={() => update(() => cancelDeliveryPlan(subscription, day))}>جدولة الإلغاء</Button>
            <Button onClick={() => setDay(subscription.endsDay)}>الانتقال إلى نهاية المدة</Button>
          </Space>
        </>}
        {error ? <Alert type="warning" showIcon title={error} /> : null}
        <Button onClick={() => { setSubscription(null); setConsent(false); setRenewalConsent(false); setRenewalConfirmed(false);
          setEligible(true); setOrderStore('restaurant-1'); setSubtotal(500); setDay(0); setError(''); }}>
          إعادة دورة الاشتراك
        </Button>
      </Space>
    </Card>
  </Space>;
}

export function DeliverySubscriptionStudy({session}:{session:Session}) {
  return <section aria-label="اشتراكات التوصيل"><Space orientation="vertical" size="middle" style={{width:'100%'}}>
    <Alert type="info" showIcon title="دراسة اشتراك التوصيل"
      description="هذه تجربة محلية ببيانات افتراضية دون دفع حقيقي." />
    <DeliveryStudyPlans session={session}/>
    <DeliveryStudy/>
  </Space></section>;
}
