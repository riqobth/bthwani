import {useState} from 'react';
import {Alert,Button,Card,Input,Space,Statistic,Typography} from 'antd';
import {Field,NumberField,attempt,grid,units} from '../../ui/StudyFields';
import {budgetUsed,createBudget,estimateIntelligencePlan,markUnknown,reserveBudget,settleBudget,stopBudget,type Budget} from './intelligence-study';

export function IntelligenceStudy() {
  const [plan, setPlan] = useState({ monthlyFee: 500, subscribers: 10, requestsPerSubscriber: 20, maxRequestCost: 15 });
  const estimate = estimateIntelligencePlan(plan);
  const planFields: [keyof typeof plan, string, number][] = [
    ['monthlyFee', 'سعر الخطة الشهري المقترح', 1_000_000], ['subscribers', 'المشتركون المتوقعون', 10_000],
    ['requestsPerSubscriber', 'الطلبات لكل مشترك', 100], ['maxRequestCost', 'أقصى تكلفة للطلب', 10_000],
  ];
  const [limit, setLimit] = useState(100);
  const [budget, setBudget] = useState<Budget>(() => createBudget(100));
  const [id, setId] = useState('request-1');
  const [reservation, setReservation] = useState(40);
  const [actual, setActual] = useState(25);
  const [error, setError] = useState('');
  function update(action: () => Budget) { attempt(action, setBudget, setError); }
  function reset(value = limit) { setLimit(value); setBudget(createBudget(value)); setId('request-1'); setError(''); }
  return <Space orientation="vertical" size="middle" style={{ width: '100%' }}>
    <Typography.Paragraph>اقتراح خطة مدفوعة اختيارية للمساعدة بالذكاء مع حد للطلبات. تبقى الوظائف الأساسية متاحة دونها. لا يجري الاتصال بأي نموذج أو تحصيل أي مبلغ.</Typography.Paragraph>
    <Card size="small" title="تقدير الخطة المدفوعة">
      <Space orientation="vertical" size="middle" style={{ width: '100%' }}>
        <Typography.Text>جميع الأسعار والتكاليف بوحدات تجريبية. يوافق العميل على السعر والحدود قبل أي تفعيل فعلي.</Typography.Text>
        <div style={grid}>{planFields.map(([key, label, max]) => <NumberField key={key} id={`ai-plan-${key}`}
          label={label} max={max} value={plan[key]} onChange={value => {
            if (key !== 'requestsPerSubscriber' || value > 0) setPlan(old => ({ ...old, [key]: value }));
          }} />)}</div>
        <div style={grid}>
          <Card size="small"><Statistic title="الإيراد المقترح" value={estimate.revenue} /></Card>
          <Card size="small"><Statistic title="أقصى تكلفة للمزود" value={estimate.maximumCost} /></Card>
          <Card size="small"><Statistic title="الهامش قبل المصاريف الأخرى" value={estimate.contribution} /></Card>
        </div>
        <Button onClick={() => setPlan({ monthlyFee: 500, subscribers: 10, requestsPerSubscriber: 20, maxRequestCost: 15 })}>
          إعادة تقدير الخطة
        </Button>
      </Space>
    </Card>
    <Typography.Text strong>تجربة حجز تكلفة المزود</Typography.Text>
    <Typography.Text>عند غياب نتيجة المزود يبقى الحجز قائمًا حتى المطابقة.</Typography.Text>
    <div style={grid}>
      <NumberField id="ai-limit" label={'حد الميزانية (' + units + ')'} value={limit} max={1_000_000} onChange={reset} />
      <Field id="ai-id" label="معرّف الطلب"><Input id="ai-id" dir="ltr" maxLength={64} value={id}
        onChange={event => setId(event.target.value)} /></Field>
      <NumberField id="ai-reserve" label="أقصى تكلفة للطلب" value={reservation} max={1_000_000} onChange={setReservation} />
      <NumberField id="ai-actual" label="التكلفة المؤكدة عند المطابقة" value={actual} max={1_000_000} onChange={setActual} />
    </div>
    <Space wrap>
      <Button type="primary" onClick={() => update(() => reserveBudget(budget, id, reservation))}>حجز طلب</Button>
      <Button onClick={() => update(() => markUnknown(budget, id))}>تسجيل نتيجة مجهولة</Button>
      <Button onClick={() => update(() => settleBudget(budget, id, actual))}>مطابقة التكلفة</Button>
      <Button danger onClick={() => update(() => stopBudget(budget))}>إيقاف الطلبات الجديدة</Button>
      <Button onClick={() => reset()}>إعادة التجربة</Button>
    </Space>
    {error ? <Alert type="warning" showIcon title={error} /> : null}
    {budget.stopped ? <Alert type="warning" showIcon title="الطلبات الجديدة متوقفة" /> : null}
    <div style={grid}>
      <Card size="small"><Statistic title="المحجوز والمستهلك" value={budgetUsed(budget)} /></Card>
      <Card size="small"><Statistic title="الميزانية المتبقية" value={budget.limit - budgetUsed(budget)} /></Card>
    </div>
    {budget.requests.length ? <ul>{budget.requests.map(request => <li key={request.id}>
      <bdi>{request.id}</bdi> · {request.state === 'reserved' ? 'محجوز' : request.state === 'unknown' ? 'مجهول' : 'تمت المطابقة'}
      {' · '}{request.actual ?? request.reserved} وحدة
    </li>)}</ul> : null}
  </Space>;
}
