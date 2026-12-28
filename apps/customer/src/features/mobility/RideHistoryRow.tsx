import { formatMoney, type ProductClient as Client, type Ride, type RideStatus, type RideVehicleClass, type Session } from '@bthwani/api-client';
import {AssignedVehicleLabel} from '@bthwani/ui/assigned-vehicle';
import { Badge, Body, Button, ItemTitle, Row, Stack } from '@bthwani/ui/components';
import { RideRating } from './RideRating';
import { router } from 'expo-router';
import {CustomerCaptainTip} from '../finance/CustomerCaptainTip';

export type FareReview = { id: number; revision: number; amount: number; currency: string };
export type CancelReview = { id: number; revision: number };

const classLabels: Record<RideVehicleClass, string> = {
  economy: 'اقتصادية',
  comfort: 'مريحة',
  motorcycle: 'دراجة نارية',
};

const statusMeta: Record<RideStatus, { label: string; tone: 'warning' | 'accent' | 'success' | 'neutral' }> = {
  requested: { label: 'بانتظار كابتن', tone: 'warning' },
  assigned: { label: 'تم قبول الرحلة', tone: 'accent' },
  arrived: { label: 'وصل الكابتن', tone: 'accent' },
  in_progress: { label: 'الرحلة جارية', tone: 'accent' },
  completed: { label: 'مكتملة', tone: 'success' },
  cancelled: { label: 'ملغاة', tone: 'neutral' },
};

type Props = {
  ride: Ride;
  client: Client;
  session: Session;
  scope: string;
  busy: boolean;
  fareReview?: FareReview;
  cancelReview?: CancelReview;
  onUpdated: (updated: Ride) => void;
  onDenied: () => void;
  onReviewFare: (review?: FareReview) => void;
  onApproveFare: (review: FareReview) => void;
  onReviewCancel: (review?: CancelReview) => void;
  onCancelRide: (ride: Ride) => void;
  onClearError: () => void;
};

export function RideHistoryRow({
  ride, client, session, scope, busy, fareReview, cancelReview,
  onUpdated, onDenied, onReviewFare, onApproveFare, onReviewCancel, onCancelRide, onClearError,
}: Props) {
  return (
    <Stack gap="xs" padding="md" borderWidth={1} borderColor="border" radius="control">
      <Row alignItems="center" justifyContent="space-between" gap="sm" flexWrap="wrap">
        <ItemTitle>{`رحلة #${ride.id}`}</ItemTitle>
        <Row gap="xs" flexWrap="wrap">
          <Badge tone="neutral">{classLabels[ride.vehicleClass]}</Badge>
          <Badge tone={statusMeta[ride.status].tone}>{statusMeta[ride.status].label}</Badge>
        </Row>
      </Row>
      <AssignedVehicleLabel vehicle={ride.assignedVehicle} />
      <Body size="caption" color="muted">{`من: ${ride.pickupAddress} · إلى: ${ride.dropoffAddress}`}</Body>
      {ride.pickupAccessNote ? <Body size="caption" color="muted">{`تفاصيل الانطلاق: ${ride.pickupAccessNote}`}</Body> : null}
      {ride.pickupLatitude != null && ride.pickupLongitude != null ? (
        <Body size="caption" color="muted">{`إحداثيات الانطلاق: ${ride.pickupLatitude.toFixed(5)}, ${ride.pickupLongitude.toFixed(5)}`}</Body>
      ) : null}
      {ride.dropoffAccessNote ? <Body size="caption" color="muted">{`تفاصيل الوصول: ${ride.dropoffAccessNote}`}</Body> : null}
      {ride.dropoffLatitude != null && ride.dropoffLongitude != null ? (
        <Body size="caption" color="muted">{`إحداثيات الوصول: ${ride.dropoffLatitude.toFixed(5)}, ${ride.dropoffLongitude.toFixed(5)}`}</Body>
      ) : null}
      {ride.status === 'completed' ? (
        <Stack gap="xs">
          <ItemTitle>إيصال الرحلة</ItemTitle>
          {ride.fareApproved && ride.fareMinor != null && ride.fareCurrency ? (
            <Body>{`الأجرة النهائية: ${formatMoney(ride.fareMinor, ride.fareCurrency)}`}</Body>
          ) : <Body color="muted">الأجرة النهائية غير متاحة في السجل.</Body>}
          <Body size="caption" color="muted">لا يثبت هذا الإيصال تحصيل الدفع.</Body>
        </Stack>
      ) : ride.fareMinor != null && ride.fareCurrency ? (
        <Body>{`الأجرة: ${formatMoney(ride.fareMinor, ride.fareCurrency)}`}</Body>
      ) : ride.status === 'requested' ? <Body color="muted">بانتظار تحديد الأجرة.</Body> : null}
      {ride.status === 'completed' ? (
        <RideRating ride={ride} client={client} session={session} onUpdated={onUpdated} onDenied={onDenied} />
      ) : null}
      {ride.status==='completed'&&ride.captainPersonId!=null&&ride.fareCurrency?
        <CustomerCaptainTip key={scope+':ride:'+ride.id} client={client} session={session} scope={scope} kind="ride" id={ride.id}/>:null}
      {(ride.status === 'completed' || ride.status === 'cancelled') && ride.captainPersonId != null ? (
        <Button compact variant="ghost" onPress={() => router.push({pathname:'/',params:{supportRide:String(ride.id)}})}>
          الإبلاغ عن غرض مفقود
        </Button>
      ) : null}
      {ride.status === 'requested' && ride.fareMinor != null && ride.fareCurrency && !ride.fareApproved ? (
        fareReview?.id === ride.id && fareReview.revision === ride.revision &&
          fareReview.amount === ride.fareMinor && fareReview.currency === ride.fareCurrency ? (
          <Stack gap="xs">
            <Body>{`تأكيد الموافقة على ${formatMoney(fareReview.amount, fareReview.currency)}؟`}</Body>
            <Button disabled={busy} onPress={() => onApproveFare(fareReview)}>تأكيد الموافقة على الأجرة</Button>
            <Button variant="ghost" disabled={busy} onPress={() => onReviewFare(undefined)}>رجوع</Button>
          </Stack>
        ) : (
          <Stack gap="xs">
            {fareReview?.id === ride.id ? (
              <Body role="status" color="muted">
                {fareReview.amount !== ride.fareMinor || fareReview.currency !== ride.fareCurrency
                  ? `تغيّرت الأجرة من ${formatMoney(fareReview.amount, fareReview.currency)} إلى ${formatMoney(ride.fareMinor, ride.fareCurrency)}. راجع الأجرة الجديدة.`
                  : 'تغيّرت تفاصيل الرحلة. راجع الأجرة مجددًا قبل الموافقة.'}
              </Body>
            ) : null}
            <Button variant="primary" disabled={busy} onPress={() => {
              if (ride.fareMinor == null || !ride.fareCurrency) return;
              onClearError();
              onReviewFare({ id: ride.id, revision: ride.revision, amount: ride.fareMinor, currency: ride.fareCurrency });
            }}>مراجعة الأجرة</Button>
          </Stack>
        )
      ) : null}
      {ride.status === 'requested' && ride.fareApproved ? <Body color="muted">تمت الموافقة على الأجرة.</Body> : null}
      {ride.status === 'requested' || ride.status === 'assigned' ? (
        cancelReview?.id === ride.id && cancelReview.revision === ride.revision ? (
          <Stack gap="xs">
            <Body>هل تريد تأكيد إلغاء هذه الرحلة؟</Body>
            <Button disabled={busy} onPress={() => onCancelRide(ride)}>تأكيد إلغاء الرحلة</Button>
            <Button compact variant="ghost" disabled={busy} onPress={() => onReviewCancel(undefined)}>الاحتفاظ بالرحلة</Button>
          </Stack>
        ) : (
          <Stack gap="xs">
            {cancelReview?.id === ride.id ? <Body role="status" color="muted">تغيّرت حالة الرحلة. راجعها قبل تأكيد الإلغاء.</Body> : null}
            <Button compact variant="ghost" disabled={busy} onPress={() => onReviewCancel({ id: ride.id, revision: ride.revision })}>إلغاء الرحلة</Button>
          </Stack>
        )
      ) : null}
    </Stack>
  );
}
