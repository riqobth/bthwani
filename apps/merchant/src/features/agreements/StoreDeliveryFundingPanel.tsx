import {ServiceError, type productClient, type Session} from '@bthwani/api-client';
import {Badge, Banner, Body, Button, Card, EmptyState, Field, Row, SectionTitle, Stack} from '@bthwani/ui/components';
import {useEffect, useRef, useState} from 'react';

type Props = {
 client: ReturnType<typeof productClient>;
 session: Session;
 storeId: number;
};

type Funding = {
 storeId: number;
 currency: string;
 currentVersion: string | null;
 versions: {
  versionId: string;
  previousVersion: string | null;
  sponsor: 'platform' | 'store';
  scope: 'synthetic_threshold_exemption';
  consented: boolean;
  activated: boolean;
 }[];
};

export function StoreDeliveryFundingPanel(props: Props) {
 return <FundingEditor key={`${props.client.context(props.session)}:${props.storeId}`} {...props}/>;
}

function FundingEditor({client, session, storeId}: Props) {
 const [currency, setCurrency] = useState('YER');
 const [funding, setFunding] = useState<Funding | null>(null);
 const [confirmation, setConfirmation] = useState<string | null>(null);
 const [busy, setBusy] = useState(false);
 const [message, setMessage] = useState('');
 const [denied, setDenied] = useState(false);
 const generation = useRef(0);
 const running = useRef(false);


 async function read(code: string, request: number) {
  const result = await client.storeDeliveryFunding(session, storeId, code);
  if (generation.current !== request) return null;
  if (result.storeId !== storeId || result.currency !== code) throw new ServiceError(503);
  setFunding(result);
  return result;
 }

 async function load() {
  if (running.current || !/^[A-Z]{3}$/.test(currency)) return;
  const request = ++generation.current;
  running.current = true;
  setBusy(true);
  setConfirmation(null);
  setMessage('');
  setDenied(false);
  setFunding(null);
  try {
   await read(currency, request);
  } catch (error) {
   if (generation.current !== request) return;
   if (error instanceof ServiceError && [401, 403, 404].includes(error.status)) setDenied(true);
   else setMessage('تعذر تحميل اتفاقيات التغطية. أعد المحاولة.');
  } finally {
   if (generation.current === request) {running.current = false; setBusy(false);}
  }
 }

 // biome-ignore lint/correctness/useExhaustiveDependencies: the keyed editor loads its initial currency once.
 useEffect(() => {void load(); return () => {generation.current++; running.current = false;};}, []);

 async function consent(version: string) {
  if (running.current || !funding || confirmation !== version) return;
  const code = funding.currency;
  const request = ++generation.current;
  running.current = true;
  setBusy(true);
  setConfirmation(null);
  setMessage('');
  let acknowledged = false;
  try {
   await client.consentStoreDeliveryFunding(session, storeId, version);
   acknowledged = true;
  } catch {
   // Consent is idempotent by version. Read the original outcome before offering another attempt.
  }
  if (generation.current !== request) return;
  setFunding(null);
  try {
   const result = await read(code, request);
   if (!result) return;
   if (result.versions.some(v => v.versionId === version && v.consented)) {
    setMessage('تم تسجيل الموافقة التجريبية. ينتظر التفعيل مراجعة المالية.');
   } else {
    setMessage(acknowledged ? 'تعذر التحقق من تسجيل الموافقة. حدّث الحالة قبل المحاولة.' :
     'لم تتأكد الموافقة. راجع الحالة المعروضة قبل إعادة المحاولة.');
   }
  } catch (error) {
   if (generation.current !== request) return;
   if (error instanceof ServiceError && [401, 403, 404].includes(error.status)) setDenied(true);
   setMessage('تعذر التحقق من نتيجة الموافقة. حدّث الاتفاقيات قبل إعادة المحاولة.');
  } finally {
   if (generation.current === request) {running.current = false; setBusy(false);}
  }
 }

 return <Card padding="lg" gap="md" testID="store-delivery-funding">
  <Stack gap="xs">
   <SectionTitle>اتفاقيات تغطية حد التوصيل المجاني</SectionTitle>
   <Body color="muted">اتفاقيات تجريبية للتطوير فقط. تحدد الجهة التي تغطي الإعفاء عند بلوغ حد المجانية. لا تفعّل رسومًا أو تحويلات مالية حقيقية.</Body>
  </Stack>
  <Field label="رمز العملة من ثلاثة أحرف" value={currency} maxLength={3} autoCapitalize="characters"
   disabled={busy} onChangeText={value => {
    setCurrency(value.toUpperCase()); setFunding(null); setConfirmation(null); setMessage(''); setDenied(false);
   }}/>
  <Button variant="secondary" disabled={busy || !/^[A-Z]{3}$/.test(currency)} onPress={() => void load()}>
   {funding ? 'تحديث الاتفاقيات' : 'عرض الاتفاقيات'}
  </Button>
  {busy ? <Body color="muted">جارٍ التحقق من الاتفاقيات…</Body> : null}
  {denied ? <Banner tone="warning" role="alert">عرض الاتفاقيات والموافقة عليها متاحان لمالك المتجر المخوّل فقط.</Banner> : null}
  {funding?.versions.length === 0 ? <EmptyState title="لا توجد اتفاقيات لهذه العملة."/> : null}
  {funding?.versions.map(v => <Card key={v.versionId} padding="md" gap="md">
   <Row alignItems="center" flexWrap="wrap" gap="sm">
    <Body emphasis="strong">{v.sponsor === 'platform' ? 'تغطية الإعفاء من المنصة' : 'تغطية الإعفاء من المتجر'}</Body>
    {funding.currentVersion === v.versionId ? <Badge tone="success">الاتفاقية الحالية</Badge> :
     <Badge tone={v.consented ? 'success' : 'warning'}>{v.consented ? 'الموافقة مسجلة' : 'بانتظار الموافقة'}</Badge>}
   </Row>
   <Body color="muted">العملة · {funding.currency}</Body>
   <Body color="muted">مرجع النسخة · {v.versionId}</Body>
   {v.activated && funding.currentVersion !== v.versionId ? <Body color="muted">نسخة سابقة</Body> : null}
   {!v.activated && !v.consented && v.previousVersion === funding.currentVersion ?
    confirmation === v.versionId ? <Stack gap="sm" background="control" padding="md" radius="control">
     <Body emphasis="strong">هل توافق على تغطية الإعفاء وفق هذه النسخة التجريبية؟</Body>
     <Body>{v.sponsor === 'platform' ? 'المنصة هي جهة التغطية المحددة.' : 'المتجر هو جهة التغطية المحددة.'}</Body>
     <Row flexWrap="wrap" gap="sm">
      <Button disabled={busy} onPress={() => void consent(v.versionId)}>تأكيد الموافقة التجريبية</Button>
      <Button variant="ghost" disabled={busy} onPress={() => setConfirmation(null)}>إلغاء</Button>
     </Row>
    </Stack> : <Button variant="secondary" disabled={busy} onPress={() => setConfirmation(v.versionId)}>مراجعة الموافقة</Button>
    : null}
   {!v.activated && v.previousVersion !== funding.currentVersion ?
    <Body color="muted">تغيّرت الاتفاقية الحالية. يلزم اقتراح نسخة جديدة.</Body> : null}
  </Card>)}
  {message ? <Banner tone="info" role="status">{message}</Banner> : null}
 </Card>;
}
