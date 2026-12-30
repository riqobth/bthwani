import { useEffect, useRef, useState } from 'react';
import { ServiceError, type LoyaltyProgram, type LoyaltyProgramUpdate, type productClient, type Session } from '@bthwani/api-client';
import { merchantRequestId, supportsMerchantRequestId } from '../../commands/request-id';
import { Banner, Body, Button, Card, Field, Stack, Title } from '@bthwani/ui/components';

type Props = { client: ReturnType<typeof productClient>; session: Session; storeId: number; disabled?: boolean };

export function MerchantLoyaltyProgram({client, session, storeId, disabled}: Props) {
  const [program,setProgram] = useState<LoyaltyProgram | null | undefined>();
  const [currency,setCurrency] = useState('');
  const [points,setPoints] = useState('');
  const [minor,setMinor] = useState('');
  const [busy,setBusy] = useState(false);
  const [message,setMessage] = useState('');
  const [reload,setReload] = useState(0);
  const [pending,setPending] = useState<LoyaltyProgramUpdate | null>(null);
  const generation = useRef(0);
  function accept(p: LoyaltyProgram | null) {
    setProgram(p);
    setCurrency(p?.currency ?? '');
    setPoints(p ? String(p.pointsPerUnit) : '');
    setMinor(p ? String(p.eligibleMinorPerUnit) : '');
  }
  // biome-ignore lint/correctness/useExhaustiveDependencies: Reload repeats the read; accept only updates state.
  useEffect(() => {
    const n = ++generation.current;
    setProgram(undefined); setMessage(''); setBusy(false); setPending(null);
    void client.readStoreLoyaltyProgram(session,storeId).then(p => {
      if (generation.current === n) accept(p);
    }).catch((e: unknown) => {
      if (generation.current !== n) return;
      if (e instanceof ServiceError && e.status === 404) accept(null);
      else setMessage('تعذّر تحميل برنامج الولاء. أعد المحاولة.');
    });
    return () => { generation.current++; };
  },[client,session,storeId,reload]);
  const positive = (s: string) => /^[0-9]+$/.test(s) && Number.isSafeInteger(Number(s)) && Number(s)>0;
  const valid = /^[A-Z]{3}$/.test(currency) && positive(points) && positive(minor);
  async function submit(command: LoyaltyProgramUpdate) {
    if (busy || disabled) return;
    const n = generation.current;
    setPending(command); setBusy(true); setMessage('');
    try {
      const written = await client.writeStoreLoyaltyProgram(session,storeId,command);
      const p = pending ? await client.readStoreLoyaltyProgram(session,storeId) : written;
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
    if (busy || pending || program === undefined || (!stop && !valid) || (stop && !program) || disabled || !supportsMerchantRequestId()) return;
    void submit({
      requestId: merchantRequestId(), fundingParty: 'store',
      expectedRevision: program?.revision ?? 0, active: !stop,
      currency: stop && program ? program.currency : currency,
      pointsPerUnit: stop && program ? program.pointsPerUnit : Number(points),
      eligibleMinorPerUnit: stop && program ? program.eligibleMinorPerUnit : Number(minor),
      eligibleStoreIds: [storeId],
    });
  }
  return <Card><Stack gap="md">
    <Title>قواعد ولاء المتجر</Title>
    <Body>يموّل المتجر نقاط المنتجات المؤهلة بعد الخصم عند اكتمال الطلب وتسويته. يحفظ الإيقاف النقاط القائمة.</Body>
    {pending && !busy ? <Button onPress={()=>void submit(pending)}>إعادة محاولة الحفظ نفسه</Button> : null}
    {message ? <Banner tone="info">{message}</Banner> : null}
    {program === undefined && message ? <Button variant="secondary" onPress={()=>setReload(n=>n+1)}>إعادة تحميل البرنامج</Button> : null}
    {program !== undefined ? <>
      <Body>{program ? (program.active ? 'البرنامج نشط' : 'البرنامج متوقف') : 'لم يُضبط البرنامج بعد'}</Body>
      <Field label="العملة" value={currency} onChangeText={s=>setCurrency(s.toUpperCase())} maxLength={3} disabled={disabled||busy||!!pending}/>
      <Field label="عدد النقاط لكل وحدة" value={points} onChangeText={setPoints} keyboardType="numeric" disabled={disabled||busy||!!pending}/>
      <Field label="قيمة الوحدة بالوحدة النقدية الصغرى" value={minor} onChangeText={setMinor} keyboardType="numeric" disabled={disabled||busy||!!pending}/>
      <Body>تحدد القواعد عدد النقاط مقابل قيمة المنتجات المؤهلة بعد الخصم.</Body>
      <Button disabled={disabled||busy||!!pending||!valid||!supportsMerchantRequestId()} onPress={()=>void save(false)}>حفظ وتفعيل البرنامج</Button>
      {program?.active ? <Button variant="secondary" disabled={disabled||busy||!!pending} onPress={()=>void save(true)}>إيقاف القواعد</Button> : null}
    </> : null}
  </Stack></Card>;
}
