import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { Platform } from 'react-native';
import {
  isDefiniteWriteRejection,
  ServiceError,
  type ManagedDiscoveryReel,
  type Session,
  type productClient,
} from '@bthwani/api-client';
import { Badge, Banner, Body, Button, Card, EmptyState, Field, Row, SectionTitle, Stack } from '@bthwani/ui/components';
import { createCommandSlot } from '../../../commands/command-slot';
import { webCommandStorage } from '../../../commands/command-storage';
import { merchantRequestId, supportsMerchantRequestId } from '../../../commands/request-id';

type MerchantClient = ReturnType<typeof productClient>;

const statusLabels: Record<ManagedDiscoveryReel['status'], { label: string; tone: 'success' | 'warning' | 'neutral' }> = {
  draft: { label: 'مسودة', tone: 'neutral' },
  pending_review: { label: 'بانتظار مراجعة المشغل', tone: 'warning' },
  published: { label: 'منشور', tone: 'success' },
  rejected: { label: 'مرفوض', tone: 'warning' },
  taken_down: { label: 'مسحوب', tone: 'neutral' },
};

type ReelCheckpoint = { requestId: string; fingerprint: string };
function validCheckpoint(value: unknown): value is ReelCheckpoint {
  if (!value || typeof value !== 'object') return false;
  const v = value as Partial<ReelCheckpoint>;
  return typeof v.requestId === 'string' && /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(v.requestId) &&
    typeof v.fingerprint === 'string' && /^[0-9a-f]{64}$/.test(v.fingerprint);
}
async function fingerprint(value: unknown): Promise<string> {
  const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(JSON.stringify(value)));
  return Array.from(new Uint8Array(digest), byte => byte.toString(16).padStart(2, '0')).join('');
}

export function StoreReelsPanel({
  client,
  session,
  storeId,
}: {
  client: MerchantClient;
  session: Session;
  storeId: number;
}) {
  const [reels, setReels] = useState<ManagedDiscoveryReel[]>([]);
  const [loading, setLoading] = useState(false);
  const [busy, setBusy] = useState(false);
  const [title, setTitle] = useState('');
  const [description, setDescription] = useState('');
  const [rightsReference, setRightsReference] = useState('');
  const [rightsConfirmed, setRightsConfirmed] = useState(false);
  const [videoBase64, setVideoBase64] = useState('');
  const [reading, setReading] = useState(false);
  const fileRead = useRef(0);
  const submitting = useRef(false);
  const [pending, setPending] = useState<ReelCheckpoint | 'unavailable' | null>(null);
  const [reviewed, setReviewed] = useState<string | null>(null);
  const scope = client.context(session);
  const slot = useMemo(() => Platform.OS === 'web' && scope && /^[a-f0-9]{64}$/.test(scope)
    ? createCommandSlot<ReelCheckpoint>({
      prefix: 'bthwani.merchant.reel.v1.', scope, entityKey: storeId, storage: webCommandStorage,
      validate: validCheckpoint, requestId: value => value.requestId,
    }) : null, [scope, storeId]);

  useEffect(() => {
    setPending(slot?.read() ?? null);
    setReviewed(null);
  }, [slot]);
  const [notice, setNotice] = useState<{ tone: 'success' | 'warning'; text: string } | null>(null);

  const loadReels = useCallback(async () => {
    setLoading(true);
    try {
      const list = await client.listStoreReels(session, storeId);
      setReels(list);
      return true;
    } catch {
      setReels([]);
      return false;
    } finally {
      setLoading(false);
    }
  }, [client, session, storeId]);

  useEffect(() => {
    void loadReels();
  }, [loadReels]);

  async function handleSubmit() {
    if (submitting.current || reading) return;
    if (!videoBase64 || title.trim().length < 2 || rightsReference.trim().length < 2 || !rightsConfirmed) {
      setNotice({ tone: 'warning', text: 'أكمل العنوان ومرجع الحقوق وأرفق فيديو MP4 وأكّد الموافقة.' });
      return;
    }
    setBusy(true);
    submitting.current = true;
    setReviewed(null);
    setNotice(null);
    let checkpoint: ReelCheckpoint | null = null;
    try {
      if (!slot || !supportsMerchantRequestId()) throw new Error('Checkpoint unavailable');
      const content = {
        targetType: 'store' as const, targetId: storeId, title: title.trim(),
        ...(description.trim() ? { description: description.trim() } : {}),
        videoBase64, rightsReference: rightsReference.trim(), rightsConfirmed: true as const,
      };
      const hash = await fingerprint(content);
      const saved = slot.read();
      if (saved === 'unavailable') throw new Error('Checkpoint unavailable');
      checkpoint = saved ?? { requestId: merchantRequestId(), fingerprint: hash };
      if (!saved && !slot.write(checkpoint)) throw new Error('Checkpoint unavailable');
      setPending(checkpoint);
      if (checkpoint.fingerprint !== hash) {
        setNotice({ tone: 'warning', text: 'توجد محاولة معلقة ببيانات مختلفة. راجع القائمة قبل إرسال فيديو جديد.' });
        return;
      }
      await client.submitStoreReel(session, storeId, {
        ...content, requestId: checkpoint.requestId,
      });
      slot.remove(checkpoint.requestId);
      setPending(slot.read());
      setTitle('');
      setDescription('');
      setRightsReference('');
      setRightsConfirmed(false);
      setVideoBase64('');
      await loadReels();
      setNotice({ tone: 'success', text: 'تم إرسال الفيديو للمراجعة. لا يظهر للعملاء قبل موافقة المشغل.' });
    } catch (err) {
      if (checkpoint && err instanceof ServiceError && [400, 404, 409].includes(err.status)) {
        slot?.remove(checkpoint.requestId);
        setPending(slot?.read() ?? null);
      }
      if (err instanceof ServiceError && err.status === 400) {
        setNotice({ tone: 'warning', text: 'تحقق من صيغة الفيديو (MP4) والبيانات المطلوبة.' });
      } else if (!isDefiniteWriteRejection(err)) {
        await loadReels();
        setNotice({ tone: 'warning', text: 'لم تتأكد نتيجة الإرسال. راجع القائمة قبل إعادة المحاولة.' });
      } else {
        setNotice({ tone: 'warning', text: 'تعذّر إرسال الفيديو حاليًا.' });
      }
    } finally {
      submitting.current = false;
      setBusy(false);
    }
  }

  return (
    <Card padding="lg" gap="md">
      <Stack gap="xs">
        <SectionTitle>ريلز المتجر</SectionTitle>
        <Body color="muted">
          أرسل فيديو MP4 قصيرًا لمراجعة المشغل. لا يظهر الفيديو للعميل قبل اعتماده ونشره، ولا يغيّر السعر أو المخزون.
        </Body>
      </Stack>

      {notice ? <Banner tone={notice.tone}>{notice.text}</Banner> : null}
      {pending ? <Stack gap="sm">
        <Banner tone="warning">توجد محاولة إرسال معلقة. أعد اختيار البيانات والفيديو نفسيهما للتحقق من النتيجة.</Banner>
        {pending !== 'unavailable' ? <Button variant="ghost" disabled={busy} onPress={() => {
          const requestId = pending.requestId;
          void loadReels().then(loaded => {
            const saved = slot?.read();
            if (loaded && !submitting.current && saved && saved !== 'unavailable' && saved.requestId === requestId) {
              setReviewed(requestId);
            }
          });
        }}>مراجعة القائمة</Button> : null}
        {pending !== 'unavailable' && reviewed === pending.requestId ? <Button variant="ghost" disabled={busy} onPress={() => {
          if (submitting.current) return;
          slot?.remove(pending.requestId);
          setPending(slot?.read() ?? null);
          setReviewed(null);
        }}>إغلاق المحاولة بعد التحقق من نتيجتها</Button> : null}
      </Stack> : null}

      <Field
        label="عنوان الريل"
        aria-label="عنوان الريل"
        placeholder="مثال: جولة سريعة في مخبز التجربة"
        value={title}
        onChangeText={setTitle}
        disabled={busy}
      />
      <Field
        label="وصف مختصر (اختياري)"
        aria-label="وصف الريل"
        placeholder="وصف قصير للمشاهدين"
        value={description}
        onChangeText={setDescription}
        disabled={busy}
      />
      <Field
        label="مرجع حقوق الوسائط"
        aria-label="مرجع حقوق الوسائط"
        placeholder="مثال: تصوير المتجر الذاتي 2026"
        value={rightsReference}
        onChangeText={setRightsReference}
        disabled={busy}
      />

      {Platform.OS === 'web' ? (
        <input
          type="file"
          accept="video/mp4"
          aria-label="اختيار فيديو MP4"
          onChange={(e) => {
            const file = e.target.files?.[0];
            const read = ++fileRead.current;
            setVideoBase64('');
            if (!file || file.size > 5 * 1024 * 1024) {
              setReading(false);
              if (file) setNotice({ tone: 'warning', text: 'حجم الفيديو يتجاوز الحد المسموح.' });
              return;
            }
            setReading(true);
            const reader = new FileReader();
            reader.onload = () => {
              if (read !== fileRead.current) return;
              const result = typeof reader.result === 'string' ? reader.result : '';
              const comma = result.indexOf(',');
              setVideoBase64(comma >= 0 ? result.slice(comma + 1) : result);
              setReading(false);
            };
            reader.onerror = () => {
              if (read !== fileRead.current) return;
              setReading(false);
              setNotice({ tone: 'warning', text: 'تعذر قراءة الفيديو.' });
            };
            reader.readAsDataURL(file);
          }}
        />
      ) : (
        <Body color="muted">رفع ملفات الفيديو MP4 متاح حاليًا من واجهة الويب.</Body>
      )}

      <Button
        variant={rightsConfirmed ? 'secondary' : 'ghost'}
        disabled={busy}
        onPress={() => setRightsConfirmed((v) => !v)}>
        {rightsConfirmed ? '✓ أؤكد امتلاكي لحقوق نشر هذا الفيديو' : 'أؤكد امتلاكي لحقوق نشر هذا الفيديو'}
      </Button>

      <Row gap="sm" flexWrap="wrap">
        <Button variant="primary" disabled={busy || reading} onPress={() => void handleSubmit()}>
          {busy ? 'جارٍ الإرسال…' : 'إرسال للمراجعة'}
        </Button>
        <Button variant="ghost" disabled={loading} onPress={() => void loadReels()}>
          تحديث القائمة
        </Button>
      </Row>

      {!reels.length ? (
        <EmptyState title="لا توجد ريلز مرسلة لهذا المتجر بعد." />
      ) : (
        <Stack gap="sm">
          {reels.map((r) => (
            <Card key={r.id} padding="md" gap="xs">
              <Row justifyContent="space-between" alignItems="center" flexWrap="wrap" gap="xs">
                <Body emphasis="strong">{`#${r.id} · ${r.title}`}</Body>
                <Badge tone={statusLabels[r.status].tone}>{statusLabels[r.status].label}</Badge>
              </Row>
              {r.reviewNote ? <Body color="muted">{`ملاحظة المراجعة: ${r.reviewNote}`}</Body> : null}
            </Card>
          ))}
        </Stack>
      )}
    </Card>
  );
}
