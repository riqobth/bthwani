import { useEffect, useRef, useState } from 'react';
import { Alert, Button, Card, Form, Input, InputNumber, Select, Space, Typography } from 'antd';
import { ServiceError, type LoyaltyProgram, type LoyaltyProgramUpdate, type productClient, type Session } from '@bthwani/api-client';

type Props = { client: ReturnType<typeof productClient>; session: Session };

export function PlatformLoyaltyProgram({client,session}: Props) {
  const [program,setProgram] = useState<LoyaltyProgram | null | undefined>();
  const [stores,setStores] = useState<{value:number;label:string}[]>([]);
  const [selected,setSelected] = useState<number[]>([]);
  const [currency,setCurrency] = useState('');
  const [points,setPoints] = useState<number | null>(null);
  const [minor,setMinor] = useState<number | null>(null);
  const [busy,setBusy] = useState(false);
  const [message,setMessage] = useState('');
  const [reload,setReload] = useState(0);
  const [pending,setPending] = useState<LoyaltyProgramUpdate | null>(null);
  const generation = useRef(0);
  function accept(p: LoyaltyProgram | null) {
    setProgram(p); setSelected(p?.eligibleStoreIds ?? []); setCurrency(p?.currency ?? '');
    setPoints(p?.pointsPerUnit ?? null); setMinor(p?.eligibleMinorPerUnit ?? null);
  }
  // biome-ignore lint/correctness/useExhaustiveDependencies: Reload repeats the read; accept only updates state.
  useEffect(() => {
    const n = ++generation.current;
    setProgram(undefined); setMessage(''); setBusy(false); setPending(null);
    void Promise.all([
      client.operatorPublishedStores(session),
      client.readPlatformLoyaltyProgram(session).catch((e: unknown) => {
        if (e instanceof ServiceError && e.status === 404) return null;
        throw e;
      }),
    ]).then(([rows,p]) => {
      if (generation.current !== n) return;
      setStores(rows.map(s=>({value:s.id,label:s.name}))); accept(p);
    }).catch(() => {
      if (generation.current === n) setMessage('تعذّر تحميل برنامج الولاء. أعد المحاولة.');
    });
    return () => { generation.current++; };
  },[client,session,reload]);
  const positive = (v: number | null): v is number => v !== null && Number.isSafeInteger(v) && v > 0;
  const valid = /^[A-Z]{3}$/.test(currency) && positive(points) && positive(minor) && selected.length > 0;
  async function submit(command: LoyaltyProgramUpdate) {
    if (busy) return;
    const n = generation.current;
    setPending(command); setBusy(true); setMessage('');
    try {
      const written = await client.writePlatformLoyaltyProgram(session,command);
      const p = pending ? await client.readPlatformLoyaltyProgram(session) : written;
      if (generation.current === n) { accept(p); setPending(null); setMessage('تم حفظ القواعد.'); }
    } catch (e) {
      if (generation.current !== n) return;
      if (e instanceof ServiceError && [400,401,403,409].includes(e.status)) {
        setPending(null); setProgram(undefined);
        setMessage('تعذّر حفظ القواعد. أعد تحميل البرنامج لمراجعة أحدث نسخة.');
      } else setMessage('تعذّر تأكيد الحفظ. أعد محاولة الطلب نفسه للتحقق.');
    } finally { if (generation.current === n) setBusy(false); }
  }
  function save(stop: boolean) {
    if (busy || pending || program === undefined || (!stop && !valid) || (stop && !program) || !globalThis.crypto?.randomUUID) return;
    void submit({
      requestId: crypto.randomUUID(), fundingParty: 'platform',
      expectedRevision: program?.revision ?? 0, active: !stop,
      currency: stop && program ? program.currency : currency,
      pointsPerUnit: stop && program ? program.pointsPerUnit : Number(points),
      eligibleMinorPerUnit: stop && program ? program.eligibleMinorPerUnit : Number(minor),
      eligibleStoreIds: stop && program ? program.eligibleStoreIds : selected,
    });
  }
  return <Card title="قواعد ولاء المنصة">
    <Space direction="vertical" size="middle" style={{width:'100%'}}>
      <Typography.Text>تموّل المنصة نقاط المنتجات المؤهلة بعد الخصم عند اكتمال الطلب وتسويته.</Typography.Text>
      {pending && !busy && <Button onClick={()=>void submit(pending)}>إعادة محاولة الحفظ نفسه</Button>}
      {message && <Alert type="info" title={message}/>}
      {program === undefined && message && <Button onClick={()=>setReload(n=>n+1)}>إعادة تحميل البرنامج</Button>}
      {program !== undefined && <>
        <Typography.Text>{program ? (program.active ? 'البرنامج نشط' : 'البرنامج متوقف') : 'لم يُضبط البرنامج بعد'}</Typography.Text>
        <Form layout="vertical"><Form.Item label="المتاجر المؤهلة" htmlFor="loyalty-stores">
        <Select id="loyalty-stores" aria-label="المتاجر المؤهلة" mode="multiple" showSearch optionFilterProp="label" options={stores} value={selected} onChange={setSelected} disabled={busy||!!pending} style={{width:'100%'}}/>
          </Form.Item>
        <Form.Item label="العملة" htmlFor="loyalty-currency">
        <Input id="loyalty-currency" value={currency} maxLength={3} onChange={e=>setCurrency(e.target.value.toUpperCase())} disabled={busy||!!pending}/>
        </Form.Item><Form.Item label="عدد النقاط لكل وحدة" htmlFor="loyalty-points">
        <InputNumber id="loyalty-points" value={points} min={1} precision={0} onChange={setPoints} disabled={busy||!!pending}/>
        </Form.Item><Form.Item label="قيمة الوحدة بالوحدة النقدية الصغرى" htmlFor="loyalty-minor">
        <InputNumber id="loyalty-minor" value={minor} min={1} precision={0} onChange={setMinor} disabled={busy||!!pending}/></Form.Item></Form>
        <Space>
          <Button type="primary" disabled={!valid || busy || !!pending || !globalThis.crypto?.randomUUID} loading={busy} onClick={()=>void save(false)}>حفظ وتفعيل البرنامج</Button>
          {program?.active && <Button disabled={busy||!!pending} onClick={()=>void save(true)}>إيقاف القواعد</Button>}
        </Space>
      </>}
    </Space>
  </Card>;
}
