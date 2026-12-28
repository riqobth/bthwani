import { useCallback, useEffect, useRef, useState } from 'react';
import { uuid } from 'expo';
import {
  ServiceError,
  type CaptainAppeal,
  type CaptainAppealState,
  type CaptainAppealTargetType,
  type Session,
  type productClient,
} from '@bthwani/api-client';
import {
  Badge,
  Banner,
  Body,
  Button,
  Card,
  EmptyState,
  Field,
  ItemTitle,
  Row,
  SectionTitle,
  Stack,
} from '@bthwani/ui/components';

const targetTypeLabels: Record<CaptainAppealTargetType, string> = {
  rating: 'تقييم',
  decision: 'قرار تشغيلي',
  delivery_review: 'مراجعة توصيل',
  ride_decision: 'قرار رحلة',
};

const targetTypes: CaptainAppealTargetType[] = [
  'rating',
  'decision',
  'delivery_review',
  'ride_decision',
];

const stateMeta: Record<
  CaptainAppealState,
  { label: string; tone: 'warning' | 'accent' | 'success' | 'neutral' }
> = {
  submitted: { label: 'مقدّم', tone: 'warning' },
  under_review: { label: 'قيد المراجعة', tone: 'accent' },
  upheld: { label: 'مؤيّد', tone: 'neutral' },
  overturned: { label: 'مُلغى', tone: 'success' },
};

function formatDate(iso: string): string {
  try {
    return new Intl.DateTimeFormat('ar', {
      dateStyle: 'medium',
      timeStyle: 'short',
    }).format(new Date(iso));
  } catch {
    return iso;
  }
}

export function CaptainAppealsPanel({
  client,
  session,
}: {
  client: ReturnType<typeof productClient>;
  session: Session;
}) {
  const [items, setItems] = useState<CaptainAppeal[] | null>(null);
  const [more, setMore] = useState(false);
  const [loading, setLoading] = useState(true);
  const [loadingMore, setLoadingMore] = useState(false);
  const [listError, setListError] = useState('');

  const [targetType, setTargetType] = useState<CaptainAppealTargetType>('decision');
  const [targetRef, setTargetRef] = useState('');
  const [originalDecision, setOriginalDecision] = useState('');
  const [reason, setReason] = useState('');
  const [submitting, setSubmitting] = useState(false);
  const [submitError, setSubmitError] = useState('');
  const [submitNotice, setSubmitNotice] = useState('');
  const requestIdRef = useRef<string | null>(null);
  const loadGen = useRef(0);

  const load = useCallback(async () => {
    const gen = ++loadGen.current;
    setLoading(true);
    setListError('');
    try {
      const page = await client.listCaptainAppeals(session);
      if (gen !== loadGen.current) return;
      setItems(page.items);
      setMore(page.more);
    } catch {
      if (gen !== loadGen.current) return;
      setListError('تعذّر تحميل سجل الاعتراضات حاليًا.');
    } finally {
      if (gen === loadGen.current) setLoading(false);
    }
  }, [client, session]);

  useEffect(() => {
    void load();
    return () => {
      loadGen.current++;
    };
  }, [load]);

  async function loadMore() {
    const last = items?.at(-1);
    if (!last || !more || loadingMore) return;
    setLoadingMore(true);
    setListError('');
    try {
      const page = await client.listCaptainAppeals(session, last.id);
      setItems((prev) => [...(prev ?? []), ...page.items]);
      setMore(page.more);
    } catch {
      setListError('تعذّر تحميل المزيد من الاعتراضات.');
    } finally {
      setLoadingMore(false);
    }
  }

  function resetFormAttempt() {
    requestIdRef.current = null;
    setSubmitError('');
    setSubmitNotice('');
  }

  async function submit() {
    const ref = targetRef.trim();
    const orig = originalDecision.trim();
    const why = reason.trim();
    if (!ref || !orig || !why) {
      setSubmitError('أكمل المرجع ونص القرار الأصلي وسبب الاعتراض.');
      return;
    }
    setSubmitting(true);
    setSubmitError('');
    setSubmitNotice('');
    const requestId = requestIdRef.current ?? uuid.v4();
    requestIdRef.current = requestId;
    try {
      const created = await client.submitCaptainAppeal(session, {
        requestId,
        targetType,
        targetRef: ref,
        originalDecision: orig,
        reason: why,
      });
      requestIdRef.current = null;
      setTargetRef('');
      setOriginalDecision('');
      setReason('');
      setSubmitNotice(`تم تسجيل الاعتراض #${created.id} مع حفظ القرار الأصلي كما هو.`);
      setItems((prev) =>
        prev ? [created, ...prev.filter((item) => item.id !== created.id)] : [created],
      );
    } catch (error) {
      if (error instanceof ServiceError && error.status === 409) {
        requestIdRef.current = null;
        setSubmitError('يوجد اعتراض نشط لنفس القرار أو التقييم بالفعل.');
      } else {
        setSubmitError('تعذّر إرسال الاعتراض حاليًا. يمكنك إعادة المحاولة.');
      }
    } finally {
      setSubmitting(false);
    }
  }

  return (
    <Stack gap="lg">
      <Card elevated>
        <SectionTitle>تقديم اعتراض على قرار أو تقييم</SectionTitle>
        <Body color="muted">
          يُحفظ القرار الأصلي كما هو في السجل دون تعديل أو حذف، ويُراجع اعتراضك من فريق الدعم.
        </Body>
        <Stack gap="xs">
          <Body emphasis="strong">نوع القرار</Body>
          <Row gap="xs" flexWrap="wrap">
            {targetTypes.map((type) => (
              <Button
                key={type}
                compact
                selected={targetType === type}
                variant={targetType === type ? 'tonal' : 'secondary'}
                disabled={submitting}
                onPress={() => {
                  setTargetType(type);
                  resetFormAttempt();
                }}
              >
                {targetTypeLabels[type]}
              </Button>
            ))}
          </Row>
        </Stack>
        <Field
          label="مرجع الطلب أو التقييم"
          value={targetRef}
          onChangeText={(value) => {
            setTargetRef(value);
            resetFormAttempt();
          }}
          maxLength={120}
          disabled={submitting}
        />
        <Field
          label="القرار أو التقييم الأصلي"
          value={originalDecision}
          onChangeText={(value) => {
            setOriginalDecision(value);
            resetFormAttempt();
          }}
          maxLength={1000}
          disabled={submitting}
        />
        <Field
          label="سبب الاعتراض"
          value={reason}
          onChangeText={(value) => {
            setReason(value);
            resetFormAttempt();
          }}
          maxLength={1000}
          disabled={submitting}
        />
        {submitNotice ? <Banner tone="success">{submitNotice}</Banner> : null}
        {submitError ? <Banner tone="warning" role="alert">{submitError}</Banner> : null}
        <Button variant="primary" disabled={submitting} onPress={() => void submit()}>
          {submitting ? 'جارٍ الإرسال…' : 'إرسال الاعتراض'}
        </Button>
      </Card>

      <Card>
        <Row alignItems="center" justifyContent="space-between" gap="sm" flexWrap="wrap">
          <SectionTitle>اعتراضاتي</SectionTitle>
          <Button compact variant="ghost" disabled={loading} onPress={() => void load()}>
            تحديث
          </Button>
        </Row>
        {listError ? <Banner tone="warning" role="alert">{listError}</Banner> : null}
        {loading ? (
          <Body role="status" color="muted">جارٍ تحميل الاعتراضات…</Body>
        ) : !items || items.length === 0 ? (
          <EmptyState
            title="لا توجد اعتراضات"
            description="ستظهر هنا الاعتراضات التي تقدمها مع حالة مراجعتها."
          />
        ) : (
          <Stack gap="sm">
            {items.map((appeal) => {
              const meta = stateMeta[appeal.state];
              return (
                <Stack
                  key={appeal.id}
                  gap="xs"
                  padding="md"
                  borderWidth={1}
                  borderColor="border"
                  radius="control"
                >
                  <Row alignItems="center" justifyContent="space-between" gap="sm" flexWrap="wrap">
                    <ItemTitle>{`اعتراض #${appeal.id} · ${appeal.targetRef}`}</ItemTitle>
                    <Row gap="xs" flexWrap="wrap">
                      <Badge tone="neutral">{targetTypeLabels[appeal.targetType]}</Badge>
                      <Badge tone={meta.tone}>{meta.label}</Badge>
                    </Row>
                  </Row>
                  <Body size="caption" color="muted">{`القرار الأصلي (محفوظ): ${appeal.originalDecision}`}</Body>
                  <Body size="caption">{`سبب الاعتراض: ${appeal.reason}`}</Body>
                  {appeal.outcomeNote ? (
                    <Body size="caption" emphasis="strong">{`قرار المراجعة: ${appeal.outcomeNote}`}</Body>
                  ) : null}
                  <Body size="caption" color="muted">{`تاريخ التقديم: ${formatDate(appeal.createdAt)}`}</Body>
                </Stack>
              );
            })}
            {more ? (
              <Button variant="secondary" disabled={loadingMore} onPress={() => void loadMore()}>
                {loadingMore ? 'جارٍ التحميل…' : 'عرض المزيد'}
              </Button>
            ) : null}
          </Stack>
        )}
      </Card>
    </Stack>
  );
}
