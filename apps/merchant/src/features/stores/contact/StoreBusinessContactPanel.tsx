import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { Platform } from 'react-native';
import { ServiceError, type productClient, type Session } from '@bthwani/api-client';
import { Badge, Banner, Body, Button, Card, Field, Row, SectionTitle, Stack } from '@bthwani/ui/components';
import { createCommandSlot, nativeCommandEnvironment } from '../../../commands/command-slot';
import { nativeCommandStorage, webCommandStorage } from '../../../commands/command-storage';
import { merchantRequestId, supportsMerchantRequestId } from '../../../commands/request-id';
import { sameContact, validBusinessNumber, validContactCommand, type ContactCommand, type ContactValues } from './store-business-contact';

type Props = { client: ReturnType<typeof productClient>; session: Session; storeId: number };
type Contact = Awaited<ReturnType<Props['client']['storeBusinessContact']>>;

export function StoreBusinessContactPanel({ client, session, storeId }: Props) {
  const scope = client.context(session);
  return <Editor key={`${scope ?? 'unverified'}:${storeId}`} client={client} session={session} storeId={storeId} scope={scope ?? null}/>;
}

function Editor({ client, session, storeId, scope }: Props & { scope: string | null }) {
  const slot = useMemo(() => {
    if (!scope || !/^[a-f0-9]{64}$/.test(scope)) return null;
    try {
      const native = Platform.OS !== 'web';
      return createCommandSlot<ContactCommand>({
        prefix: 'bthwani.merchant.business-contact.v1.', scope, entityKey: storeId,
        storage: native ? nativeCommandStorage : webCommandStorage,
        environment: native ? nativeCommandEnvironment(process.env.EXPO_PUBLIC_API_URL ?? '', process.env.EXPO_PUBLIC_IDENTITY_URL ?? '') : undefined,
        validate: validContactCommand, requestId: value => value.requestId,
      });
    } catch { return null; }
  }, [scope, storeId]);

  const [current, setCurrent] = useState<Contact | null>(null);
  const [draft, setDraft] = useState<ContactValues>({ contactOnly: false, phone: null, whatsapp: null });
  const [pending, setPending] = useState<ContactCommand | 'unavailable' | null>(null);
  const [review, setReview] = useState<ContactCommand | null>(null);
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
      const value = await client.storeBusinessContact(session, storeId);
      if (generation.current !== n) return;
      setCurrent(value);
      setDraft({ contactOnly: value.contactOnly, phone: value.phone, whatsapp: value.whatsapp });
    } catch (error) {
      if (generation.current !== n) return;
      setMessage(error instanceof ServiceError && [401, 403, 404].includes(error.status)
        ? 'لا تتوفر صلاحية إدارة بيانات تواصل هذا المتجر.'
        : 'تعذّر تحميل بيانات التواصل. أعد المحاولة.');
    } finally {
      if (generation.current === n) setBusy(false);
    }
  }, [client, session, storeId, slot]);

  useEffect(() => {
    void load();
    return () => { generation.current++; };
  }, [load]);

  const values: ContactValues = {
    contactOnly: draft.contactOnly,
    phone: draft.phone?.trim() || null,
    whatsapp: draft.whatsapp?.trim() || null,
  };
  const phoneValid = validBusinessNumber(values.phone);
  const whatsappValid = validBusinessNumber(values.whatsapp);
  const locked = busy || !!pending || !current;

  function change(patch: Partial<ContactValues>) {
    setDraft(previous => ({ ...previous, ...patch }));
    setReview(null);
    setMessage('');
  }

  function prepare(remove = false) {
    if (!current || locked || !slot || !supportsMerchantRequestId()) return;
    const next = remove ? { contactOnly: current.contactOnly, phone: null, whatsapp: null } : values;
    if (!validBusinessNumber(next.phone) || !validBusinessNumber(next.whatsapp) || sameContact(current, next)) return;
    const command = { ...next, revision: current.revision, requestId: merchantRequestId() };
    if (!validContactCommand(command)) return;
    setReview(command);
    setMessage('');
  }

  async function submit(command: ContactCommand) {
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
      await client.setStoreBusinessContact(session, storeId, command);
      slot.remove(command.requestId);
      if (generation.current === n) await load('تم تأكيد حفظ بيانات التواصل. نعرض أحدث حالة.');
    } catch (error) {
      if (generation.current !== n) return;
      if (error instanceof ServiceError && [400, 409].includes(error.status)) {
        slot.remove(command.requestId);
        await load('رُفض التعديل أو تغيّر الإصدار. راجع البيانات الحالية قبل النشر.');
      } else {
        await load('لم تتأكد نتيجة التعديل. تحقق من المحاولة نفسها قبل إجراء تعديل جديد.');
      }
    } finally {
      writing.current = false;
      if (generation.current === n) setBusy(false);
    }
  }

  function preview(value: ContactValues) {
    return <Stack gap="xs">
      <Body>{value.contactOnly ? 'ملف للتواصل فقط' : 'ملف متجر عادي'}</Body>
      <Body>{value.phone ? `هاتف النشاط · ${value.phone}` : 'هاتف النشاط · غير منشور'}</Body>
      <Body>{value.whatsapp ? `واتساب النشاط · ${value.whatsapp}` : 'واتساب النشاط · غير منشور'}</Body>
    </Stack>;
  }

  return <Card testID="store-business-contact" padding="lg" gap="md">
    <SectionTitle>بيانات تواصل النشاط العامة</SectionTitle>
    <Body color="muted">اختر ما يظهر للعملاء في صفحة المتجر. لا نستخدم رقم حسابك الخاص تلقائيًا. تظهر البيانات عند نشر المتجر وإتاحته.</Body>
    {message ? <Banner tone="warning" role="status">{message}</Banner> : null}
    {pending === 'unavailable' ? <Banner tone="warning" role="alert">تعذّر فتح سجل محاولات الحفظ لهذا الحساب.</Banner> : null}
    {pending && pending !== 'unavailable' ? <Stack gap="sm">
      <Body role="alert">توجد محاولة لم تتأكد نتيجتها. راجع بياناتها قبل إعادة إرسال الطلب نفسه.</Body>
      {preview(pending)}
      <Button disabled={busy || !current} onPress={() => void submit(pending)}>التحقق من محاولة الحفظ نفسها</Button>
    </Stack> : null}
    {current ? <>
      <Row gap="sm" alignItems="center" flexWrap="wrap">
        <Body emphasis="strong">الحالة المحفوظة</Body>
        <Badge tone="neutral">{`الإصدار ${current.revision}`}</Badge>
      </Row>
      {preview(current)}
      <Body emphasis="strong">نوع الملف</Body>
      <Body color="muted">يتيح ملف التواصل فقط عرض النشاط دون استقبال طلبات الشراء. تبقى مراسلة بثواني متاحة حتى دون أرقام عامة.</Body>
      <Row gap="sm" flexWrap="wrap">
        <Button variant="secondary" selected={!draft.contactOnly} disabled={locked}
          onPress={() => change({ contactOnly: false })}>ملف متجر عادي</Button>
        <Button variant="secondary" selected={draft.contactOnly} disabled={locked}
          onPress={() => change({ contactOnly: true })}>ملف للتواصل فقط</Button>
      </Row>
      <Field testID="business-contact-phone" label="هاتف النشاط للنشر" value={draft.phone ?? ''} disabled={locked}
        keyboardType="phone-pad" autoCapitalize="none" autoCorrect={false} maxLength={16}
        placeholder="+967…" error={phoneValid ? undefined : 'أدخل رقمًا دوليًا يبدأ بعلامة + ورمز الدولة.'}
        onChangeText={phone => change({ phone })}/>
      {draft.phone ? <Button variant="ghost" disabled={locked} onPress={() => change({ phone: null })}>إزالة هاتف النشاط</Button> : null}
      <Field testID="business-contact-whatsapp" label="رقم واتساب للنشر" value={draft.whatsapp ?? ''} disabled={locked}
        keyboardType="phone-pad" autoCapitalize="none" autoCorrect={false} maxLength={16}
        placeholder="+967…" error={whatsappValid ? undefined : 'أدخل رقمًا دوليًا يبدأ بعلامة + ورمز الدولة.'}
        onChangeText={whatsapp => change({ whatsapp })}/>
      {draft.whatsapp ? <Button variant="ghost" disabled={locked} onPress={() => change({ whatsapp: null })}>إزالة رقم واتساب</Button> : null}
      <Row gap="sm" flexWrap="wrap">
        <Button disabled={locked || !phoneValid || !whatsappValid || sameContact(current, values) ||
          !slot || !supportsMerchantRequestId()} onPress={() => prepare()}>معاينة ومراجعة النشر</Button>
        {current.phone || current.whatsapp ? <Button variant="secondary" disabled={locked || !slot || !supportsMerchantRequestId()}
          onPress={() => prepare(true)}>مراجعة إزالة أرقام التواصل المنشورة</Button> : null}
      </Row>
    </> : null}
    {review && !pending ? <Stack gap="sm">
      <Body emphasis="strong" role="alert">راجع ما سيظهر للعامة عند نشر المتجر</Body>
      {preview(review)}
      <Body color="muted">بتأكيدك تسمح بعرض الأرقام المحددة في هذه المعاينة للعملاء. تُزال الأرقام التي تركتها فارغة.</Body>
      <Button disabled={busy} onPress={() => void submit(review)}>تأكيد نشر بيانات النشاط</Button>
      <Button variant="ghost" disabled={busy} onPress={() => setReview(null)}>إلغاء المراجعة</Button>
    </Stack> : null}
    <Button variant="ghost" disabled={busy} onPress={() => void load()}>تحديث بيانات التواصل</Button>
  </Card>;
}
