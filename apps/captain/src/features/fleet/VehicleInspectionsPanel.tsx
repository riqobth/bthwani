import { useCallback, useEffect, useRef, useState } from 'react';
import * as Crypto from 'expo-crypto';
import {
  ServiceError, type CaptainVehicle, type Session, type SubmitVehicleInspectionInput,
  type VehicleInspectionFindings, type VehicleInspectionReport, type productClient,
} from '@bthwani/api-client';
import { Badge, Banner, Body, Button, Card, Field, Row, SectionTitle, SkeletonCard, Stack } from '@bthwani/ui-expo/components';
import { useProductDateTime } from '@bthwani/ui-expo/date-time';
import { InvalidInspectionDraft, readInspectionDraft, saveInspectionDraft } from './inspection-storage';

type Props = {
  client: ReturnType<typeof productClient>;
  session: Session;
  vehicle: CaptainVehicle;
  onRefreshVehicle: () => Promise<void>;
};

export function VehicleInspectionsPanel({ client, session, vehicle, onRefreshVehicle }: Props) {
  const formatDate = useProductDateTime();
  const [reports, setReports] = useState<VehicleInspectionReport[]>([]);
  const [hasOlder, setHasOlder] = useState(false);
  const [loadingOlder, setLoadingOlder] = useState(false);
  const [pending, setPending] = useState<SubmitVehicleInspectionInput | null>(null);
  const [finding, setFinding] = useState<VehicleInspectionFindings | null>(null);
  const [notes, setNotes] = useState('');
  const [loading, setLoading] = useState(true);
  const [busy, setBusy] = useState(false);
  const busyRef = useRef(false);
  const [ready, setReady] = useState(false);
  const [reportsLoaded, setReportsLoaded] = useState(false);
  const [invalidDraft, setInvalidDraft] = useState(false);
  const [confirmDiscard, setConfirmDiscard] = useState(false);
  const [notice, setNotice] = useState('');
  const [error, setError] = useState('');

  const load = useCallback(async () => {
    setLoading(true);
    setError('');
    setReady(false);
    setReportsLoaded(false);
    setInvalidDraft(false);
    setConfirmDiscard(false);
    try {
      const draft = await readInspectionDraft(vehicle.captainPersonId);
      setPending(draft);
      setReady(true);
    } catch (err) {
      if (err instanceof InvalidInspectionDraft) setInvalidDraft(true);
      setError('تعذر استعادة الطلب المعلق.');
    }
    try {
      const page = await client.captainVehicleInspections(session);
      setReports(page);
      setHasOlder(page.length === 50);
      setReportsLoaded(true);
    } catch {
      setError('تعذر تحميل تقارير الفحص.');
    } finally {
      setLoading(false);
    }
  }, [client, session, vehicle.captainPersonId]);

  useEffect(() => { void load(); }, [load]);

  async function loadOlder() {
    const cursor = reports.at(-1)?.id;
    if (!cursor || loadingOlder || busy || loading) return;
    setLoadingOlder(true);
    setError('');
    try {
      const page = await client.captainVehicleInspections(session, cursor);
      if (page.some(item => reports.some(previous => previous.id === item.id))) throw new Error('Duplicate report');
      setReports(previous => [...previous, ...page]);
      setHasOlder(page.length === 50);
    } catch {
      setError('تعذر تحميل التقارير الأقدم. أعد المحاولة.');
    } finally { setLoadingOlder(false); }
  }

  async function discardInvalidDraft() {
    if (!confirmDiscard) { setConfirmDiscard(true); return; }
    try {
      await saveInspectionDraft(vehicle.captainPersonId, null);
      await load();
    } catch {
      setError('تعذر مسح المسودة التالفة.');
    }
  }

  async function submit() {
    if (busyRef.current || !ready) return;
    if (!pending && (!finding || (finding === 'reported' && !notes.trim()))) {
      setError('اختر نتيجة الملاحظات وأدخل التفاصيل عند وجودها.');
      return;
    }
    busyRef.current = true;
    setBusy(true);
    setError('');
    setNotice('');
    let command = pending;
    try {
      if (!command && finding) {
        command = { requestId: Crypto.randomUUID(), vehicleRevision: vehicle.revision, findings: finding, notes: notes.trim() };
        await saveInspectionDraft(vehicle.captainPersonId, command);
        setPending(command);
      }
      if (!command) return;
      const report = await client.submitVehicleInspection(session, command);
      await saveInspectionDraft(vehicle.captainPersonId, null);
      setPending(null);
      setFinding(null);
      setNotes('');
      setNotice(`تم تسجيل تقرير الفحص. #${report.id}`);
      try {
        const page = await client.captainVehicleInspections(session);
        setReports(page);
        setHasOlder(page.length === 50);
      } catch {
        setError('تم تسجيل التقرير، وتعذر تحديث القائمة. حدّث التقارير لعرضها.');
      }
    } catch (err) {
      if (err instanceof ServiceError && err.status === 400 && command) {
        try {
          await saveInspectionDraft(vehicle.captainPersonId, null);
          setPending(null);
          setError('راجع ملاحظات الفحص وأعد التسجيل.');
        } catch {
          setError('تعذر استعادة الطلب المعلق. أعد المحاولة.');
        }
      } else if (err instanceof ServiceError && err.status === 409 && command) {
        try {
          await saveInspectionDraft(vehicle.captainPersonId, null);
          setPending(null);
          setFinding(null);
          setNotes('');
          setError('تعذر مطابقة الطلب مع بيانات المركبة. حدّثها قبل تسجيل تقرير جديد.');
          await onRefreshVehicle();
        } catch {
          setError('تعذر استعادة الطلب المعلق. أعد المحاولة.');
        }
      } else {
        setError('تعذر تأكيد التسجيل. أعد المحاولة لاستعادة الطلب نفسه.');
      }
    } finally {
      busyRef.current = false;
      setBusy(false);
    }
  }

  return (
    <Card padding="lg" gap="md" testID="captain-vehicle-inspections">
      <SectionTitle>تقارير فحص المركبة</SectionTitle>
      <Body color="muted">سجّل ملاحظاتك على المركبة. التقرير لا يمنح اعتمادًا للقيادة أو الإسناد. يمكن تحميل التقارير الأقدم.</Body>
      {loading ? <SkeletonCard lines={2} /> : (
        <Stack gap="sm">
          {invalidDraft ? (
            <Stack gap="sm">
              <Body color="muted">راجع التقارير المسجلة قبل مسح المسودة التالفة.</Body>
              <Button variant="secondary" disabled={!reportsLoaded} onPress={() => void discardInvalidDraft()}>
                {confirmDiscard ? 'تأكيد مسح المسودة التالفة' : 'مسح المسودة التالفة'}
              </Button>
            </Stack>
          ) : pending ? <Banner tone="warning">يوجد طلب فحص لم يتأكد تسجيله. أعد إرساله بالبيانات نفسها.</Banner> : (
            <>
              <Row gap="sm" flexWrap="wrap">
                <Button selected={finding === 'none'} variant={finding === 'none' ? 'tonal' : 'secondary'} onPress={() => setFinding('none')}>لا ملاحظات</Button>
                <Button selected={finding === 'reported'} variant={finding === 'reported' ? 'tonal' : 'secondary'} onPress={() => setFinding('reported')}>توجد ملاحظات</Button>
              </Row>
              <Field label="ملاحظات الفحص" value={notes} maxLength={500} disabled={busy} onChangeText={setNotes} />
            </>
          )}
          <Row gap="sm" flexWrap="wrap">
            <Button variant="primary" disabled={busy || loadingOlder || !ready || (!pending && !finding)} onPress={() => void submit()}>
              {pending ? 'إعادة إرسال التقرير' : 'تسجيل تقرير الفحص'}
            </Button>
            <Button variant="ghost" disabled={busy || loadingOlder} onPress={() => void load()}>تحديث التقارير</Button>
          </Row>
          {reports.length === 0 ? <Body color="muted">لا توجد تقارير فحص مسجلة.</Body> : reports.map(report => (
            <Stack key={report.id} gap="xs">
              <Row gap="sm" flexWrap="wrap">
                <Badge tone={report.findings === 'reported' ? 'warning' : 'neutral'}>
                  {report.findings === 'reported' ? 'توجد ملاحظات' : 'لا ملاحظات'}
                </Badge>
                <Body>{report.plateNumber} · {formatDate(report.reportedAt)}</Body>
              </Row>
              {report.notes ? <Body color="muted">{report.notes}</Body> : null}
            </Stack>
          ))}
          {hasOlder ? <Button variant="secondary" disabled={loadingOlder || busy} onPress={() => void loadOlder()}>
            {loadingOlder ? 'جارٍ التحميل…' : 'تحميل تقارير أقدم'}
          </Button> : null}
        </Stack>
      )}
      {notice ? <Banner tone="success">{notice}</Banner> : null}
      {error ? <Banner tone="warning" role="alert">{error}</Banner> : null}
    </Card>
  );
}
