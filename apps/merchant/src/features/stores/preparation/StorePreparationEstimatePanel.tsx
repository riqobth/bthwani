import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { Platform } from 'react-native';
import { parseIntegerInput, ServiceError, type productClient, type Session } from '@bthwani/api-client';
import { Badge, Banner, Body, Button, Card, Field, Row, SectionTitle, Stack } from '@bthwani/ui/components';
import { createCommandSlot, nativeCommandEnvironment } from '../../../commands/command-slot';
import { nativeCommandStorage, webCommandStorage } from '../../../commands/command-storage';
import { merchantRequestId, supportsMerchantRequestId } from '../../../commands/request-id';
import { maxPreparationMinutes, validPreparationCommand, type PreparationCommand } from './store-preparation-estimate';

type Props = { client: ReturnType<typeof productClient>; session: Session; storeId: number };
type Estimate = Awaited<ReturnType<Props['client']['storePreparationEstimate']>>;

export function StorePreparationEstimatePanel({ client, session, storeId }: Props) {
  const scope = client.context(session);
  return <Editor key={`${scope ?? 'unverified'}:${storeId}`} client={client} session={session} storeId={storeId} scope={scope ?? null}/>;
}

function Editor({ client, session, storeId, scope }: Props & { scope: string | null }) {
  const slot = useMemo(() => {
    if (!scope || !/^[a-f0-9]{64}$/.test(scope)) return null;
    try {
      const native = Platform.OS !== 'web';
      return createCommandSlot<PreparationCommand>({
        prefix: 'bthwani.merchant.preparation-estimate.v1.', scope, entityKey: storeId,
        storage: native ? nativeCommandStorage : webCommandStorage,
        environment: native ? nativeCommandEnvironment(process.env.EXPO_PUBLIC_API_URL ?? '', process.env.EXPO_PUBLIC_IDENTITY_URL ?? '') : undefined,
        validate: validPreparationCommand, requestId: command => command.requestId,
      });
    } catch { return null; }
  }, [scope, storeId]);
  const [current, setCurrent] = useState<Estimate | null>(null);
  const [raw, setRaw] = useState('');
  const [pending, setPending] = useState<PreparationCommand | 'unavailable' | null>(null);
  const [review, setReview] = useState<PreparationCommand | null>(null);
  const [message, setMessage] = useState('');
  const [busy, setBusy] = useState(false);
  const generation = useRef(0);
  const writing = useRef(false);

  const load = useCallback(async (notice = '') => {
    const n = ++generation.current;
    setBusy(true);
    setCurrent(null);
    setReview(null);
    setPending(slot?.read() ?? (slot ? null : 'unavailable'));
    setMessage(notice);
    try {
      const value = await client.storePreparationEstimate(session, storeId);
      if (generation.current !== n) return;
      setCurrent(value);
      setRaw(value.minutes === null ? '' : String(value.minutes));
    } catch (error) {
      if (generation.current !== n) return;
      setMessage(error instanceof ServiceError && [401, 403, 404].includes(error.status)
        ? 'لا تتوفر صلاحية إدارة تقدير تجهيز هذا المتجر.'
        : 'تعذّر تحميل تقدير التجهيز. أعد المحاولة.');
    } finally {
      if (generation.current === n) setBusy(false);
    }
  }, [client, session, storeId, slot]);

  useEffect(() => {
    void load();
    return () => { generation.current++; };
  }, [load]);

  const minutes = parseIntegerInput(raw, 1, maxPreparationMinutes);
  const locked = busy || !!pending || !current;
  const invalid = raw.trim() !== '' && minutes === null;
  function prepare(clear = false) {
    if (!current || locked || !slot || !supportsMerchantRequestId() || (!clear && minutes === null)) return;
    const value = clear ? null : minutes;
    if (value === current.minutes) return;
    const command = { requestId: merchantRequestId(), revision: current.revision, minutes: value };
    if (!validPreparationCommand(command)) return;
    setReview(command);
    setMessage('');
  }

  async function submit(command: PreparationCommand) {
    if (writing.current || !slot) return;
    const saved = slot.read();
    if (saved === 'unavailable' || (saved && saved.requestId !== command.requestId)) {
      setMessage('توجد محاولة أخرى تحتاج إلى التحقق قبل المتابعة.');
      return;
    }
    if (!saved && !slot.write(command)) {
      setMessage('تعذّر حفظ محاولة آمنة. لم يُرسل التعديل.');
      return;
    }
    writing.current = true;
    const n = ++generation.current;
    setBusy(true);
    setPending(command);
    setReview(null);
    setMessage('');
    try {
      await client.setStorePreparationEstimate(session, storeId, command);
      slot.remove(command.requestId);
      if (generation.current === n) await load('تم تأكيد حفظ تقدير التجهيز. نعرض أحدث حالة.');
    } catch (error) {
      if (generation.current !== n) return;
      if (error instanceof ServiceError && [400, 409].includes(error.status)) {
        slot.remove(command.requestId);
        await load('رُفض التعديل أو تغيّر الإصدار. راجع التقدير الحالي.');
      } else {
        await load('لم تتأكد نتيجة التعديل. تحقق من المحاولة نفسها قبل إجراء تعديل جديد.');
      }
    } finally {
      writing.current = false;
      if (generation.current === n) setBusy(false);
    }
  }

  const label = (value: number | null) => value === null ? 'لا يوجد تقدير' : `${value.toLocaleString('ar')} دقيقة`;
  return <Card testID="store-preparation-estimate" padding="lg" gap="md">
    <SectionTitle>تقدير وقت تجهيز الطلبات</SectionTitle>
    <Body color="muted">حدد الوقت المتوقع لتجهيز الطلب في المتجر بالدقائق. يمكنك تحديث التقدير أو إزالته لاحقًا.</Body>
    {message ? <Banner tone="warning" role="status">{message}</Banner> : null}
    {pending === 'unavailable' ? <Banner tone="warning" role="alert">تعذّر فتح سجل محاولات الحفظ لهذا الحساب.</Banner> : null}
    {pending && pending !== 'unavailable' ? <Stack gap="sm">
      <Body role="alert">توجد محاولة لم تتأكد نتيجتها.</Body>
      <Body>{`التقدير المطلوب · ${label(pending.minutes)}`}</Body>
      <Button disabled={busy || !current} onPress={() => void submit(pending)}>التحقق من محاولة الحفظ نفسها</Button>
    </Stack> : null}
    {current ? <>
      <Row gap="sm" alignItems="center" flexWrap="wrap">
        <Body emphasis="strong">التقدير المحفوظ</Body>
        <Badge tone="neutral">{`الإصدار ${current.revision}`}</Badge>
      </Row>
      <Body>{label(current.minutes)}</Body>
      <Field testID="store-preparation-minutes" label="وقت التجهيز بالدقائق" value={raw} disabled={locked}
        keyboardType="number-pad" inputMode="numeric" maxLength={10}
        error={invalid ? 'أدخل عددًا صحيحًا موجبًا ضمن النطاق المسموح.' : undefined}
        onChangeText={value => { setRaw(value); setReview(null); setMessage(''); }}/>
      <Row gap="sm" flexWrap="wrap">
        <Button disabled={locked || minutes === null || minutes === current.minutes || !slot || !supportsMerchantRequestId()}
          onPress={() => prepare()}>مراجعة تقدير التجهيز</Button>
        {current.minutes !== null ? <Button variant="secondary" disabled={locked || !slot || !supportsMerchantRequestId()}
          onPress={() => prepare(true)}>مراجعة إزالة التقدير</Button> : null}
      </Row>
    </> : null}
    {review && !pending ? <Stack gap="sm">
      <Body emphasis="strong" role="alert">{`راجع التغيير · ${label(review.minutes)}`}</Body>
      <Button disabled={busy} onPress={() => void submit(review)}>تأكيد حفظ التقدير</Button>
      <Button variant="ghost" disabled={busy} onPress={() => setReview(null)}>إلغاء المراجعة</Button>
    </Stack> : null}
    <Button variant="ghost" disabled={busy} onPress={() => void load()}>تحديث تقدير التجهيز</Button>
  </Card>;
}
