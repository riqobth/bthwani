import Feather from '@expo/vector-icons/Feather';
import { DirectionsButton } from '../delivery/navigation/DirectionsButton';
import { parcelDestination } from '../delivery/navigation/transport-directions';
import {
  formatMoney,
  parcelQuoteExpired,
  formatParcelWeight,
  parcelQuoteTimeLabel,
  parcelReturnAllowed,
  type CaptainParcel,
  type ParcelExceptionReason,
  type ParcelItemType,
  type ParcelSizeClass,
  type ParcelStatus,
  type TransitionCaptainParcelInput,
  type Session,
  type productClient,
} from '@bthwani/api-client';
import {useEffect,useState} from 'react';
import {AssignedVehicleLabel} from '@bthwani/ui/assigned-vehicle';
import {
  Badge,
  Body,
  Button,
  Card,
  EmptyState,
  Field,
  ItemTitle,
  MetricTile,
  Row,
  SectionTitle,
  Stack,
} from '@bthwani/ui/components';
import {selectionReady,useAssignmentSelection,VehicleConfirmation} from '../fleet/AssignmentBinding';
import type {Commit} from '@bthwani/ui/delivery-board';
import {useDesignTheme} from '@bthwani/ui/theme';

const statusMeta: Record<ParcelStatus, {label: string; tone: 'warning' | 'accent' | 'success' | 'neutral'}> = {
  requested: {label: 'بانتظار قبول', tone: 'warning'},
  quoted: {label: 'تم التسعير', tone: 'accent'},
  accepted: {label: 'مقبول', tone: 'accent'},
  in_transit: {label: 'قيد التوصيل', tone: 'accent'},
  exception: {label: 'تعذّر التسليم', tone: 'warning'},
  delivered: {label: 'تم التسليم', tone: 'success'},
  returned: {label: 'مرتجع', tone: 'neutral'},
  cancelled: {label: 'ملغى', tone: 'neutral'},
};

const itemTypeLabels: Record<ParcelItemType, string> = {
  documents: 'مستندات',
  food: 'أطعمة',
  electronics: 'إلكترونيات',
  clothing: 'ملابس',
  other: 'أخرى',
};

const sizeClassLabels: Record<ParcelSizeClass, string> = {
  small: 'صغير',
  medium: 'متوسط',
  large: 'كبير',
  oversized: 'كبير جدًا',
};


const exceptionReasonLabels: Record<ParcelExceptionReason, string> = {
  recipient_unavailable: 'المستلم غير متاح',
  invalid_address: 'عنوان غير صحيح',
  recipient_refused: 'رفض الاستلام',
  damaged: 'غرض تالف',
  other: 'سبب آخر',
};

const exceptionReasons: ParcelExceptionReason[] = [
  'recipient_unavailable',
  'invalid_address',
  'recipient_refused',
  'damaged',
  'other',
];

const nextAction: Partial<Record<ParcelStatus, {action: TransitionCaptainParcelInput['action']; label: string; variant: 'primary' | 'tonal'}>> = {
  quoted: {action: 'accept', label: 'قبول الطلب', variant: 'primary'},
  accepted: {action: 'pickup', label: 'تأكيد الاستلام', variant: 'tonal'},
};

type Props = {
  parcels: CaptainParcel[];
  busy: boolean;
  commit: Commit;
  client: ReturnType<typeof productClient>;
  session: Session;
};

function ParcelHandoff({code}:{code:string}) {
  const [show,setShow]=useState(false);
  return <Stack gap="xs">
    <Body>أظهر الرمز للعميل بعد تسليم الغرض ليؤكد الاستلام من حسابه.</Body>
    {show?<ItemTitle emphasis="code">{code}</ItemTitle>:null}
    <Button variant="secondary" onPress={()=>setShow(v=>!v)}>{show?'إخفاء رمز التسليم':'عرض رمز التسليم'}</Button>
  </Stack>;
}

function ParcelExceptionForm({
  busy,
  onSubmit,
  onCancel,
}: {
  busy: boolean;
  onSubmit: (reason: ParcelExceptionReason, note: string) => void;
  onCancel: () => void;
}) {
  const [reason, setReason] = useState<ParcelExceptionReason>('recipient_unavailable');
  const [note, setNote] = useState('');
  return (
    <Stack gap="xs">
      <Body size="caption" color="muted">اختر سبب تعذّر التسليم:</Body>
      <Row gap="xs" flexWrap="wrap">
        {exceptionReasons.map(item => (
          <Button
            key={item}
            compact
            variant={reason === item ? 'primary' : 'secondary'}
            disabled={busy}
            onPress={() => setReason(item)}
          >
            {exceptionReasonLabels[item]}
          </Button>
        ))}
      </Row>
      <Field
        label="ملاحظة (اختيارية)"
        value={note}
        onChangeText={setNote}
        maxLength={240}
        disabled={busy}
      />
      <Row gap="xs" flexWrap="wrap">
        <Button compact variant="primary" disabled={busy} onPress={() => onSubmit(reason, note.trim())}>
          تسجيل تعذّر التسليم
        </Button>
        <Button compact variant="ghost" disabled={busy} onPress={onCancel}>
          إلغاء
        </Button>
      </Row>
    </Stack>
  );
}

export function CaptainParcelsPanel({parcels, busy, commit, client, session}: Props) {
  const theme = useDesignTheme();
  const {selection,refresh}=useAssignmentSelection(client,session,parcels);
  const [now,setNow]=useState(Date.now);
  const [reportingId, setReportingId] = useState<number | null>(null);
  useEffect(()=>{
    const next=Math.min(...parcels.filter(p=>p.status==='quoted'&&p.quoteExpiresAt)
      .map(p=>Date.parse(p.quoteExpiresAt??'')).filter(time=>time>now));
    if(!Number.isFinite(next))return;
    const timer=setTimeout(()=>setNow(Date.now()),Math.min(2147483647,Math.max(1,next-Date.now())));
    return ()=>clearTimeout(timer);
  },[parcels,now]);
  const mine = parcels.filter(p => p.status === 'accepted' || p.status === 'in_transit' || p.status === 'exception');
  const openRequests = parcels.filter(p => p.status === 'quoted');
  const history = parcels.filter(p => p.status === 'delivered' || p.status === 'returned' || p.status === 'cancelled');

  function transition(parcel: CaptainParcel, action: TransitionCaptainParcelInput['action']) {
    if(action==='accept'&&!selectionReady(selection))return;
    const binding=action==='accept'&&selection.status==='ready'?selection.binding:undefined;
    commit(async (client, session) => {
      const updated = await client.transitionCaptainParcel(session, parcel.id, {
        revision: parcel.revision,
        action,
        ...(binding ?? {}),
      }).catch((error:unknown)=>{refresh();throw error;});
      return `تم تحديث حالة طلب وصل لي #${updated.id} إلى «${statusMeta[updated.status].label}».`;
    }, 'تغيّرت حالة طلب وصل لي أو المركبة المختارة. راجع القائمة المحدّثة وتأكد من اختيار مركبة موثقة.');
  }

  function reportException(parcel: CaptainParcel, reason: ParcelExceptionReason, note: string) {
    commit(async (client, session) => {
      const updated = await client.reportCaptainParcelException(session, parcel.id, {
        revision: parcel.revision,
        reason,
        ...(note ? {note} : {}),
      });
      setReportingId(null);
      return `تم تسجيل تعذّر التسليم لطلب وصل لي #${updated.id}.`;
    }, 'تغيّرت حالة طلب وصل لي أو تعذّر تسجيل الاستثناء. راجع القائمة المحدّثة.');
  }

  function renderParcel(parcel: CaptainParcel) {
    const expired=parcel.status==='quoted'&&parcelQuoteExpired(parcel.quoteExpiresAt,now);
    const step = expired?undefined:nextAction[parcel.status];
    const destination = parcelDestination(parcel);
    const hasQuote = parcel.quoteMinor !== null && parcel.quoteMinor !== undefined && parcel.quoteCurrency;
    return (
      <Stack key={parcel.id} testID={`captain-parcel-${parcel.id}`} gap="xs" padding="md" borderWidth={1} borderColor="border" radius="control">
        <Row alignItems="center" justifyContent="space-between" gap="sm" flexWrap="wrap">
          <ItemTitle>{`طلب وصل لي #${parcel.id}`}</ItemTitle>
          <Row gap="xs" flexWrap="wrap">
            {hasQuote ? (
              <Badge tone="accent">{formatMoney(parcel.quoteMinor as number, parcel.quoteCurrency as string)}</Badge>
            ) : null}
            <Badge tone={statusMeta[parcel.status].tone}>{statusMeta[parcel.status].label}</Badge>
          </Row>
        </Row>
        {parcel.captainEarningsMinor != null && parcel.quoteCurrency ? (
          <Body size="caption" color="muted" role="status">
            {`${parcel.paymentStatus === 'settled' ? 'مستحقاتك المسوّاة' : parcel.paymentStatus === 'refunded' ? 'مستحقات الطلب الملغى' : 'مستحقاتك بعد التسليم'}: ${formatMoney(parcel.paymentStatus === 'refunded' ? 0 : parcel.captainEarningsMinor, parcel.quoteCurrency)}`}
          </Body>
        ) : null}
        <AssignedVehicleLabel vehicle={'assignedVehicle' in parcel?parcel.assignedVehicle:undefined}/>
        {'recipientName' in parcel ? <Body size="caption" color="muted">{`المستلم: ${parcel.recipientName}`}</Body> : null}
        {'parcelDescription' in parcel ? <Body size="caption" color="muted">{`الوصف: ${parcel.parcelDescription}`}</Body> : null}
        {parcel.itemType || parcel.sizeClass || parcel.weightGrams || parcel.fragile ? (
          <Row gap="xs" flexWrap="wrap">
            {parcel.itemType ? <Badge tone="neutral">{itemTypeLabels[parcel.itemType]}</Badge> : null}
            {parcel.sizeClass ? <Badge tone="neutral">{sizeClassLabels[parcel.sizeClass]}</Badge> : null}
            {parcel.weightGrams ? <Badge tone="neutral">{formatParcelWeight(parcel.weightGrams)}</Badge> : null}
            {parcel.fragile ? <Badge tone="warning">قابل للكسر</Badge> : null}
          </Row>
        ) : null}
        <Body size="caption" color="muted">{`من: ${'pickupAddress' in parcel ? parcel.pickupAddress : parcel.pickupAreaName ?? `منطقة #${parcel.pickupAreaId}`}`}</Body>
        {'pickupAccessNote' in parcel && parcel.pickupAccessNote ? (
          <Body size="caption" color="muted">{`تفاصيل الاستلام: ${parcel.pickupAccessNote}`}</Body>
        ) : null}
        {'pickupLatitude' in parcel && parcel.pickupLatitude != null && parcel.pickupLongitude != null ? (
          <Body size="caption" color="muted">{`إحداثيات الاستلام: ${parcel.pickupLatitude.toFixed(5)}, ${parcel.pickupLongitude.toFixed(5)}`}</Body>
        ) : null}
        <Body size="caption" color="muted">{`إلى: ${'dropoffAddress' in parcel ? parcel.dropoffAddress : parcel.dropoffAreaName ?? `منطقة #${parcel.dropoffAreaId}`}`}</Body>
        {'dropoffAccessNote' in parcel && parcel.dropoffAccessNote ? (
          <Body size="caption" color="muted">{`تفاصيل التسليم: ${parcel.dropoffAccessNote}`}</Body>
        ) : null}
        {'dropoffLatitude' in parcel && parcel.dropoffLatitude != null && parcel.dropoffLongitude != null ? (
          <Body size="caption" color="muted">{`إحداثيات التسليم: ${parcel.dropoffLatitude.toFixed(5)}, ${parcel.dropoffLongitude.toFixed(5)}`}</Body>
        ) : null}
        {'operatorNote' in parcel && parcel.operatorNote ? (
          <Body size="caption" color="muted">{`ملاحظة المشغل: ${parcel.operatorNote}`}</Body>
        ) : null}
        {parcel.status==='quoted'&&parcel.quoteExpiresAt?<Body color="muted">
          {expired?'انتهى العرض':'ينتهي العرض'} · {parcelQuoteTimeLabel(parcel.quoteExpiresAt)}
        </Body>:null}
        {destination ? <DirectionsButton context={`parcel:${parcel.id}:${parcel.status}:${destination}`}
          destination={destination} busy={busy} label={`الاتجاهات إلى ${parcel.status === 'accepted' ? 'نقطة الاستلام' : 'نقطة التسليم'}`} /> : null}
        {parcel.status==='in_transit' && 'handoffCode' in parcel ? <ParcelHandoff code={parcel.handoffCode as string}/>:null}
        {'exceptionReason' in parcel && parcel.exceptionReason ? (
          <Body size="caption" color="warning">
            {`آخر تعذّر تسليم (${parcel.exceptionCount ?? 1}): ${exceptionReasonLabels[parcel.exceptionReason]}${parcel.exceptionNote ? ` — ${parcel.exceptionNote}` : ''}`}
          </Body>
        ) : null}
        {parcel.status === 'in_transit' ? (
          reportingId === parcel.id ? (
            <ParcelExceptionForm
              busy={busy}
              onSubmit={(reason, note) => reportException(parcel, reason, note)}
              onCancel={() => setReportingId(null)}
            />
          ) : (
            <Button compact variant="ghost" disabled={busy} onPress={() => setReportingId(parcel.id)}>
              تعذّر التسليم
            </Button>
          )
        ) : null}
        {parcel.status === 'exception' ? (
          <Row gap="xs" flexWrap="wrap">
            <Button compact variant="primary" disabled={busy} onPress={() => transition(parcel, 'retry_delivery')}>
              إعادة المحاولة
            </Button>
            {('parcelPolicyReturnReasons' in parcel && parcelReturnAllowed(parcel.exceptionReason, parcel.parcelPolicyReturnReasons)) ?
              <Button compact variant="secondary" disabled={busy} onPress={() => transition(parcel, 'mark_returned')}>
                تم الإرجاع للمرسل
              </Button> :
              <Body size="caption" color="muted">الإرجاع غير متاح لهذا السبب وفق سياسة وصل لي. أعد المحاولة أو راجع المشغّل.</Body>}
          </Row>
        ) : null}
        {step ? (
          <Button
            compact
            variant={step.variant}
            disabled={busy||(parcel.status==='quoted'&&!selectionReady(selection))}
            onPress={() => transition(parcel, step.action)}
          >
            {step.label}
          </Button>
        ) : null}
      </Stack>
    );
  }

  return (
    <Stack gap="lg" testID="captain-parcels-panel">
      <Row gap="md" flexWrap="wrap">
        <MetricTile label="طلبات وصل لي الجارية" value={mine.length} tone={mine.length > 0 ? 'accent' : 'neutral'} />
        <MetricTile label="طلبات متاحة" value={openRequests.length} tone={openRequests.length > 0 ? 'warning' : 'neutral'} />
        <MetricTile label="مكتملة بالسجل" value={history.length} tone="neutral" />
      </Row>
      <Card elevated={mine.length > 0}>
        <SectionTitle>طلبات وصل لي الجارية</SectionTitle>
        {mine.length === 0 ? (
          <EmptyState
            icon={<Feather name="package" size={24} color={theme.accent} />}
            role="status"
            title="لا توجد طلبات وصل لي قيد التنفيذ حاليًا."
          />
        ) : (
          mine.map(renderParcel)
        )}
      </Card>
      <Card>
        <SectionTitle>طلبات وصل لي المتاحة</SectionTitle>
        {openRequests.length?<VehicleConfirmation selection={selection} refresh={refresh}/>:null}
        {openRequests.length === 0 ? (
          <EmptyState
            icon={<Feather name="inbox" size={24} color={theme.accent} />}
            role="status"
            title="لا توجد طلبات وصل لي جديدة الآن."
          />
        ) : (
          openRequests.map(renderParcel)
        )}
      </Card>
      {history.length ? (
        <Card>
          <SectionTitle>سجل طلبات وصل لي</SectionTitle>
          {history.map(renderParcel)}
        </Card>
      ) : null}
    </Stack>
  );
}
