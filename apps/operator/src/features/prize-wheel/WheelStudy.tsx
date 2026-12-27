import {useState} from 'react';
import {Alert,Button,Card,Input,Space,Statistic,Typography} from 'antd';
import {Field,NumberField,attempt,grid,units} from '../../ui/StudyFields';
import {drawWheel,estimateWheel,wheelPrizes} from './prize-wheel-study';

const initialWheel = { spent: 0, draws: [] as { participant: string; prize: number }[] };
export function WheelStudy() {
  const [budget, setBudget] = useState(1000);
  const [participants, setParticipants] = useState(100);
  const [participant, setParticipant] = useState('customer-1');
  const [roll, setRoll] = useState(0);
  const [wheel, setWheel] = useState(initialWheel);
  const [error, setError] = useState('');
  const estimate = estimateWheel(participants);
  function spin(value=roll) {
    attempt(() => drawWheel(wheel, participant, value, budget), next => {
      setWheel(next);
      const last = next.draws[next.draws.length - 1];
      if (last) setParticipant('customer-' + (next.draws.length + 1));
    }, setError);
  }
  function randomRoll() {
    const sample = new Uint32Array(1);
    const ceiling = Math.floor(0x1_0000_0000 / 10000) * 10000;
    do { crypto.getRandomValues(sample); } while ((sample[0] ?? ceiling) >= ceiling);
    const value=(sample[0] ?? 0) % 10000;
    setRoll(value);
    return value;
  }
  return <Space orientation="vertical" size="middle" style={{ width: '100%' }}>
    <Typography.Paragraph>عجلة مجانية بمشاركة واحدة لكل عميل في فترة التجربة. تُفحص الميزانية قبل السحب لتغطية أكبر جائزة محتملة. الجوائز هنا قيم افتراضية.</Typography.Paragraph>
    <div style={grid}>
      <NumberField id="wheel-budget" label={'ميزانية الجوائز (' + units + ')'} value={budget} max={1_000_000}
        onChange={value => { setBudget(value); setWheel(initialWheel); setError(''); }} />
      <NumberField id="wheel-participants" label="المشاركون المتوقعون" value={participants} max={1_000_000} onChange={setParticipants} />
      <Field id="wheel-participant" label="معرّف المشارك التجريبي"><Input id="wheel-participant" dir="ltr" value={participant}
        onChange={event => setParticipant(event.target.value)} maxLength={64} /></Field>
      <NumberField id="wheel-roll" label="رقم السحب من 0 إلى 9999" value={roll} max={9999} onChange={setRoll} />
    </div>
    <Typography.Text>الاحتمالات المقترحة {wheelPrizes.map((p, i) =>
      <span key={p.until}>{i ? ' · ' : ''}{p.amount} وحدة ({(p.until - (wheelPrizes[i - 1]?.until ?? 0)) / 100}٪)</span>)}</Typography.Text>
    <div style={grid}>
      <Card size="small"><Statistic title="التكلفة المتوقعة للمشاركات" value={estimate.expected} /></Card>
      <Card size="small"><Statistic title="أقصى تكلفة محتملة" value={estimate.maximum} /></Card>
    </div>
    {estimate.expected > budget ? <Alert type="warning" showIcon title="التكلفة المتوقعة تتجاوز ميزانية الجوائز" /> : null}
    <Space wrap><Button onClick={randomRoll}>توليد رقم تجريبي</Button><Button type="primary" onClick={()=>spin()}>إجراء سحب تجريبي</Button>
      <Button onClick={()=>spin(randomRoll())}>سحب عشوائي تجريبي</Button>
      <Button onClick={() => { setWheel(initialWheel); setParticipant('customer-1'); setRoll(0); setError(''); }}>إعادة التجربة</Button></Space>
    {error ? <Alert type="warning" showIcon title={error} /> : null}
    <div style={grid}><Card size="small"><Statistic title="عدد المشاركات" value={wheel.draws.length} /></Card>
      <Card size="small"><Statistic title={'المتبقي (' + units + ')'} value={budget - wheel.spent} /></Card></div>
    {wheel.draws.length ? <ul>{wheel.draws.map(draw => <li key={draw.participant}><bdi>{draw.participant}</bdi> · {draw.prize} وحدة</li>)}</ul> : null}
  </Space>;
}
