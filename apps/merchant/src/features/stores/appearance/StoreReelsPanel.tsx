import { useCallback, useEffect, useState } from 'react';
import { Platform } from 'react-native';
import {
  isDefiniteWriteRejection,
  ServiceError,
  type ManagedDiscoveryReel,
  type Session,
  type productClient,
} from '@bthwani/api-client';
import { Badge, Banner, Body, Button, Card, EmptyState, Field, Row, SectionTitle, Stack } from '@bthwani/ui/components';

type MerchantClient = ReturnType<typeof productClient>;

const statusLabels: Record<ManagedDiscoveryReel['status'], { label: string; tone: 'success' | 'warning' | 'neutral' }> = {
  draft: { label: 'مسودة', tone: 'neutral' },
  pending_review: { label: 'بانتظار مراجعة المشغل', tone: 'warning' },
  published: { label: 'منشور', tone: 'success' },
  rejected: { label: 'مرفوض', tone: 'warning' },
  taken_down: { label: 'مسحوب', tone: 'neutral' },
};

function createUuid(): string {
  if (typeof globalThis.crypto?.randomUUID === 'function') {
    return globalThis.crypto.randomUUID();
  }
  const bytes = new Uint8Array(16);
  if (typeof globalThis.crypto?.getRandomValues === 'function') {
    globalThis.crypto.getRandomValues(bytes);
  }
  bytes[6] = ((bytes[6] ?? 0) & 0x0f) | 0x40;
  bytes[8] = ((bytes[8] ?? 0) & 0x3f) | 0x80;
  const h = Array.from(bytes, (b) => b.toString(16).padStart(2, '0')).join('');
  return `${h.slice(0, 8)}-${h.slice(8, 12)}-${h.slice(12, 16)}-${h.slice(16, 20)}-${h.slice(20)}`;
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
  const [notice, setNotice] = useState<{ tone: 'success' | 'warning'; text: string } | null>(null);

  const loadReels = useCallback(async () => {
    setLoading(true);
    try {
      const list = await client.listStoreReels(session, storeId);
      setReels(list);
    } catch {
      setReels([]);
    } finally {
      setLoading(false);
    }
  }, [client, session, storeId]);

  useEffect(() => {
    void loadReels();
  }, [loadReels]);

  async function handleSubmit() {
    if (!videoBase64 || title.trim().length < 2 || rightsReference.trim().length < 2 || !rightsConfirmed) {
      setNotice({ tone: 'warning', text: 'أكمل العنوان ومرجع الحقوق وأرفق فيديو MP4 وأكّد الموافقة.' });
      return;
    }
    setBusy(true);
    setNotice(null);
    try {
      await client.submitStoreReel(session, storeId, {
        requestId: createUuid(),
        targetType: 'store',
        targetId: storeId,
        title: title.trim(),
        ...(description.trim() ? { description: description.trim() } : {}),
        videoBase64,
        rightsReference: rightsReference.trim(),
        rightsConfirmed: true,
      });
      setTitle('');
      setDescription('');
      setRightsReference('');
      setRightsConfirmed(false);
      setVideoBase64('');
      await loadReels();
      setNotice({ tone: 'success', text: 'تم إرسال الفيديو للمراجعة. لا يظهر للعملاء قبل موافقة المشغل.' });
    } catch (err) {
      if (err instanceof ServiceError && err.status === 400) {
        setNotice({ tone: 'warning', text: 'تحقق من صيغة الفيديو (MP4) والبيانات المطلوبة.' });
      } else if (!isDefiniteWriteRejection(err)) {
        await loadReels();
        setNotice({ tone: 'warning', text: 'لم تتأكد نتيجة الإرسال. راجع القائمة قبل إعادة المحاولة.' });
      } else {
        setNotice({ tone: 'warning', text: 'تعذّر إرسال الفيديو حاليًا.' });
      }
    } finally {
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
          onChange={async (e) => {
            const file = e.target.files?.[0];
            if (!file) return;
            const reader = new FileReader();
            reader.onload = () => {
              const result = typeof reader.result === 'string' ? reader.result : '';
              const comma = result.indexOf(',');
              setVideoBase64(comma >= 0 ? result.slice(comma + 1) : result);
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
        <Button variant="primary" disabled={busy} onPress={() => void handleSubmit()}>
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
