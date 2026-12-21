import Feather from '@expo/vector-icons/Feather';
import { DirectionsButton } from '../delivery/DirectionsButton';
import { parcelDestination } from '../delivery/transport-directions';
import {
  formatMoney,
  parcelQuoteExpired,
  parcelQuoteTimeLabel,
  type CaptainParcel,
  type ParcelStatus,
  type TransitionCaptainParcelInput,
} from '@bthwani/api-client';
import {useEffect,useState} from 'react';
import {
  Badge,
  Body,
  Button,
  Card,
  EmptyState,
  ItemTitle,
  MetricTile,
  Row,
  SectionTitle,
  Stack,
} from '@bthwani/ui-expo/components';
import type {Commit} from '@bthwani/ui-expo/delivery-board';
import {useDesignTheme} from '@bthwani/ui-expo/theme';

const statusMeta: Record<ParcelStatus, {label: string; tone: 'warning' | 'accent' | 'success' | 'neutral'}> = {
  requested: {label: 'بانتظار قبول', tone: 'warning'},
  quoted: {label: 'تم التسعير', tone: 'accent'},
  accepted: {label: 'مقبول', tone: 'accent'},
  in_transit: {label: 'قيد التوصيل', tone: 'accent'},
  delivered: {label: 'تم التسليم', tone: 'success'},
  cancelled: {label: 'ملغى', tone: 'neutral'},
};

const nextAction: Partial<Record<ParcelStatus, {action: TransitionCaptainParcelInput['action']; label: string; variant: 'primary' | 'tonal'}>> = {
  quoted: {action: 'accept', label: 'قبول الطرد', variant: 'primary'},
  accepted: {action: 'pickup', label: 'تأكيد الاستلام', variant: 'tonal'},
};

type Props = {
  parcels: CaptainParcel[];
  busy: boolean;
  commit: Commit;
};

function ParcelHandoff({code}:{code:string}) {
  const [show,setShow]=useState(false);
  return <Stack gap="xs">
    <Body>أظهر الرمز للعميل بعد تسليم الطرد ليؤكد الاستلام من حسابه.</Body>
    {show?<ItemTitle emphasis="code">{code}</ItemTitle>:null}
    <Button variant="secondary" onPress={()=>setShow(v=>!v)}>{show?'إخفاء رمز التسليم':'عرض رمز التسليم'}</Button>
  </Stack>;
}

export function CaptainParcelsPanel({parcels, busy, commit}: Props) {
  const theme = useDesignTheme();
  const [now,setNow]=useState(Date.now);
  useEffect(()=>{
    const next=Math.min(...parcels.filter(p=>p.status==='quoted'&&p.quoteExpiresAt)
      .map(p=>Date.parse(p.quoteExpiresAt??'')).filter(time=>time>now));
    if(!Number.isFinite(next))return;
    const timer=setTimeout(()=>setNow(Date.now()),Math.min(2147483647,Math.max(1,next-Date.now())));
    return ()=>clearTimeout(timer);
  },[parcels,now]);
  const mine = parcels.filter(p => p.status === 'accepted' || p.status === 'in_transit');
  const openRequests = parcels.filter(p => p.status === 'quoted');
  const history = parcels.filter(p => p.status === 'delivered' || p.status === 'cancelled');

  function transition(parcel: CaptainParcel, action: TransitionCaptainParcelInput['action']) {
    commit(async (client, session) => {
      const updated = await client.transitionCaptainParcel(session, parcel.id, {revision: parcel.revision, action});
      return `تم تحديث حالة الطرد #${updated.id} إلى «${statusMeta[updated.status].label}».`;
    }, 'تغيّرت حالة الطرد أو لم يعد متاحًا. راجع القائمة المحدّثة.');
  }

  function renderParcel(parcel: CaptainParcel) {
    const expired=parcel.status==='quoted'&&parcelQuoteExpired(parcel.quoteExpiresAt,now);
    const step = expired?undefined:nextAction[parcel.status];
    const destination = parcelDestination(parcel);
    const hasQuote = parcel.quoteMinor !== null && parcel.quoteMinor !== undefined && parcel.quoteCurrency;
    return (
      <Stack key={parcel.id} testID={`captain-parcel-${parcel.id}`} gap="xs" padding="md" borderWidth={1} borderColor="border" radius="control">
        <Row alignItems="center" justifyContent="space-between" gap="sm" flexWrap="wrap">
          <ItemTitle>{`طرد #${parcel.id}`}</ItemTitle>
          <Row gap="xs" flexWrap="wrap">
            {hasQuote ? (
              <Badge tone="accent">{formatMoney(parcel.quoteMinor as number, parcel.quoteCurrency as string)}</Badge>
            ) : null}
            <Badge tone={statusMeta[parcel.status].tone}>{statusMeta[parcel.status].label}</Badge>
          </Row>
        </Row>
        {'recipientName' in parcel ? <Body size="caption" color="muted">{`المستلم: ${parcel.recipientName}`}</Body> : null}
        {'parcelDescription' in parcel ? <Body size="caption" color="muted">{`الوصف: ${parcel.parcelDescription}`}</Body> : null}
        <Body size="caption" color="muted">{`من: ${'pickupAddress' in parcel ? parcel.pickupAddress : parcel.pickupAreaName ?? `منطقة #${parcel.pickupAreaId}`}`}</Body>
        <Body size="caption" color="muted">{`إلى: ${'dropoffAddress' in parcel ? parcel.dropoffAddress : parcel.dropoffAreaName ?? `منطقة #${parcel.dropoffAreaId}`}`}</Body>
        {'operatorNote' in parcel && parcel.operatorNote ? (
          <Body size="caption" color="muted">{`ملاحظة المشغل: ${parcel.operatorNote}`}</Body>
        ) : null}
        {parcel.status==='quoted'&&parcel.quoteExpiresAt?<Body color="muted">
          {expired?'انتهى العرض':'ينتهي العرض'} · {parcelQuoteTimeLabel(parcel.quoteExpiresAt)}
        </Body>:null}
        {destination ? <DirectionsButton context={`parcel:${parcel.id}:${parcel.status}:${destination}`}
          destination={destination} busy={busy} label={`الاتجاهات إلى ${parcel.status === 'accepted' ? 'نقطة الاستلام' : 'نقطة التسليم'}`} /> : null}
        {parcel.status==='in_transit' && 'handoffCode' in parcel ? <ParcelHandoff code={parcel.handoffCode as string}/>:null}
        {step ? (
          <Button
            compact
            variant={step.variant}
            disabled={busy}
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
        <MetricTile label="طرودي الجارية" value={mine.length} tone={mine.length > 0 ? 'accent' : 'neutral'} />
        <MetricTile label="طلبات متاحة" value={openRequests.length} tone={openRequests.length > 0 ? 'warning' : 'neutral'} />
        <MetricTile label="مكتملة بالسجل" value={history.length} tone="neutral" />
      </Row>
      <Card elevated={mine.length > 0}>
        <SectionTitle>طرودي الجارية</SectionTitle>
        {mine.length === 0 ? (
          <EmptyState
            icon={<Feather name="package" size={24} color={theme.accent} />}
            role="status"
            title="لا توجد طرود قيد التنفيذ حاليًا."
          />
        ) : (
          mine.map(renderParcel)
        )}
      </Card>
      <Card>
        <SectionTitle>طلبات الطرود المتاحة</SectionTitle>
        {openRequests.length === 0 ? (
          <EmptyState
            icon={<Feather name="inbox" size={24} color={theme.accent} />}
            role="status"
            title="لا توجد طلبات طرود جديدة الآن."
          />
        ) : (
          openRequests.map(renderParcel)
        )}
      </Card>
      {history.length ? (
        <Card>
          <SectionTitle>سجل الطرود</SectionTitle>
          {history.map(renderParcel)}
        </Card>
      ) : null}
    </Stack>
  );
}
