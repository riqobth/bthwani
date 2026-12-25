import type {CaptainDispatchIntent} from './dispatch-recovery';
import { useCallback, useEffect, useState } from 'react';
import {
  type Order,
  type Session,
  type StoreBthwaniCaptainCandidate,
  type productClient,
} from '@bthwani/api-client';
import {
  Badge,
  Banner,
  Body,
  Button,
  Card,
  Row,
  SkeletonCard,
  Stack,
} from '@bthwani/ui-expo/components';

const vehicleLabels = {
  bicycle: 'دراجة هوائية',
  motorcycle: 'دراجة نارية',
  car: 'سيارة',
  van: 'فان توصيل',
} as const;

type Props = {
  client: ReturnType<typeof productClient>;
  session: Session;
  order: Order;
  disabled?: boolean;
  onDispatch: (orderId:number,intent:CaptainDispatchIntent) => Promise<boolean>;
};

export function BthwaniCaptainPicker({ client, session, order, disabled = false, onDispatch }: Props) {
  const [open, setOpen] = useState(false);
  const [candidates, setCandidates] = useState<StoreBthwaniCaptainCandidate[]>([]);
  const [selectedId, setSelectedId] = useState<number | null>(null);
  const [loading, setLoading] = useState(false);
  const [loadFailed, setLoadFailed] = useState(false);
  const [submitting, setSubmitting] = useState(false);
  const [error, setError] = useState('');

  const revision = Number(order.revision);

  const loadCandidates = useCallback(async () => {
    setLoading(true);
    setLoadFailed(false);
    setError('');
    try {
      const list = await client.listStoreBthwaniCandidates(session, order.storeId);
      setCandidates(list);
      setSelectedId((prev) => (prev && list.some((c) => c.captainPersonId === prev) ? prev : null));
      return true;
    } catch {
      setCandidates([]);
      setSelectedId(null);
      setLoadFailed(true);
      setError('تعذّر تحميل قائمة كباتن بثواني المتاحين.');
      return false;
    } finally {
      setLoading(false);
    }
  }, [client, session, order.storeId]);

  useEffect(() => {
    if (open) void loadCandidates();
  }, [open, loadCandidates]);

  async function sendTargetedOffer() {
    if (disabled || selectedId === null || submitting || !Number.isSafeInteger(revision) || revision < 1) return;
    setSubmitting(true);
    setError('');
    try {
      if(await onDispatch(order.id,{kind:'target',revision,captainId:selectedId})){
        setOpen(false);
        setSelectedId(null);
      }
    } finally {
      setSubmitting(false);
    }
  }

  async function fallbackAutomatic() {
    if(disabled||submitting||!Number.isSafeInteger(revision)||revision<1)return;
    setSubmitting(true);
    try{
      if(await onDispatch(order.id,{kind:'automatic',revision}))setOpen(false);
    }finally{setSubmitting(false)}
  }

  return (
    <Stack gap="xs" testID={`merchant-captain-picker-${order.id}`}>
      <Row gap="xs" flexWrap="wrap">
        <Button
          compact
          variant="secondary"
          disabled={disabled || submitting}
          onPress={() => setOpen((value) => !value)}
        >
          {open ? 'إغلاق اختيار الكابتن' : 'اختيار كابتن بثواني محدد'}
        </Button>
        {(order.deliveryStatus === 'offered' || order.deliveryStatus === 'expired' || order.deliveryStatus === 'withdrawn') ? (
          <Button
            compact
            variant="ghost"
            disabled={disabled || submitting}
            onPress={() => void fallbackAutomatic()}
          >
            العودة للتوزيع التلقائي
          </Button>
        ) : null}
      </Row>
      {error ? <Banner tone="warning" role="alert">{error}</Banner> : null}
      {open ? (
        <Card padding="sm" gap="sm">
          <Body size="caption" color="muted">
            التوزيع التلقائي هو الافتراضي. اختيار كابتن محدد يرسل له عرضًا محدد المدة ولا ينشئ علاقة انتساب بالمتجر.
          </Body>
          {loading ? (
            <SkeletonCard lines={2} />
          ) : loadFailed ? (
            <Button variant="ghost" compact onPress={() => void loadCandidates()}>إعادة تحميل الكباتن</Button>
          ) : candidates.length === 0 ? (
            <Body color="muted">لا يوجد كباتن بثواني متاحون ومؤهلون حاليًا.</Body>
          ) : (
            <Stack gap="xs">
              {candidates.map((candidate) => (
                <Button
                  key={candidate.captainPersonId}
                  compact
                  selected={selectedId === candidate.captainPersonId}
                  variant={selectedId === candidate.captainPersonId ? 'tonal' : 'secondary'}
                  disabled={submitting}
                  onPress={() => setSelectedId(candidate.captainPersonId)}
                >
                  {candidate.vehicleType
                    ? `كابتن #${candidate.captainPersonId} · ${vehicleLabels[candidate.vehicleType]}`
                    : `كابتن #${candidate.captainPersonId}`}
                </Button>
              ))}
              {selectedId !== null ? (
                <Row alignItems="center" justifyContent="space-between" gap="xs" flexWrap="wrap">
                  <Badge tone="neutral">{`المختار: #${selectedId}`}</Badge>
                  <Button
                    compact
                    variant="primary"
                    disabled={submitting}
                    onPress={() => void sendTargetedOffer()}
                  >
                    تأكيد إرسال العرض
                  </Button>
                </Row>
              ) : null}
            </Stack>
          )}
        </Card>
      ) : null}
    </Stack>
  );
}
