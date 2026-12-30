import { type ActiveServiceArea, type CustomerAddress, formatMoney, type ProductClient as Client, type Ride, type RideStatus, type RideVehicleClass, type Session } from '@bthwani/api-client';
import {AssignedVehicleLabel} from '@bthwani/ui/assigned-vehicle';
import { Badge, Body, Button, ItemTitle, Row, Stack } from '@bthwani/ui/components';
import { CustomerRideDestinationChange } from './CustomerRideDestinationChange';
import { RideRating } from './RideRating';
import { router } from 'expo-router';
import {CustomerCaptainTip} from '../finance/CustomerCaptainTip';
import {CustomerRideOffers} from './CustomerRideOffers';
import {PassengerRideTrackingShare} from './PassengerRideTrackingShare';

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
  areas: ActiveServiceArea[];
  addresses: CustomerAddress[];
  busy: boolean;
  cancelReview?: CancelReview;
  onUpdated: (updated: Ride) => void;
  onDenied: () => void;
  onReviewCancel: (review?: CancelReview) => void;
  onCancelRide: (ride: Ride) => void;
};

export function RideHistoryRow({
  ride, client, session, scope, areas, addresses, busy, cancelReview,
  onUpdated, onDenied, onReviewCancel, onCancelRide,
}: Props) {
  return (
    <Stack testID={`customer-ride-${ride.id}`} gap="xs" padding="md" borderWidth={1} borderColor="border" radius="control">
      <Row alignItems="center" justifyContent="space-between" gap="sm" flexWrap="wrap">
        <ItemTitle>{`رحلة #${ride.id}`}</ItemTitle>
        <Row gap="xs" flexWrap="wrap">
          <Badge tone="neutral">{classLabels[ride.vehicleClass]}</Badge>
          <Badge tone={statusMeta[ride.status].tone}>{statusMeta[ride.status].label}</Badge>
        </Row>
      </Row>
      <AssignedVehicleLabel vehicle={ride.assignedVehicle} />
      <Body size="caption" color="muted">{`من: ${ride.pickupAddress}`}</Body>
      {ride.intermediateStop ? <Body size="caption" color="muted">{`وقفة وسيطة: ${ride.intermediateStop.address}`}</Body> : null}
      <Body size="caption" color="muted">{`إلى: ${ride.dropoffAddress}`}</Body>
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
      ) : null}
      {ride.status === 'completed' ? (
        <RideRating ride={ride} client={client} session={session} onUpdated={onUpdated} onDenied={onDenied} />
      ) : null}
      {ride.status==='completed'&&ride.captainPersonId!=null&&ride.fareCurrency?
        <CustomerCaptainTip key={`${scope}:ride:${ride.id}`} client={client} session={session} scope={scope} kind="ride" id={ride.id}/>:null}
      {ride.status === 'in_progress' ? <CustomerRideDestinationChange ride={ride} client={client} session={session}
        areas={areas} addresses={addresses} onUpdated={onUpdated} /> : null}
      {['assigned','arrived','in_progress'].includes(ride.status)&&ride.captainPersonId!=null?(
        <Stack gap="xs">
          <Body size="caption" color="muted">يمكنك طلب مساعدة عبر الدعم. الرد غير فوري.</Body>
          <Button compact variant="secondary" onPress={()=>router.push({pathname:'/',params:{supportRide:String(ride.id),rideSafety:'1'}})}>
            مساعدة السلامة للرحلة
          </Button>
        </Stack>
      ):null}
      {['assigned','arrived','in_progress'].includes(ride.status)&&ride.captainPersonId!=null?
        <PassengerRideTrackingShare key={`${scope}:ride-tracking:${ride.id}`} client={client} session={session} ride={ride} disabled={busy}/>:null}
      {(ride.status === 'completed' || ride.status === 'cancelled') && ride.captainPersonId != null ? (
        <Button compact variant="ghost" onPress={() => router.push({pathname:'/',params:{supportRide:String(ride.id)}})}>
          الإبلاغ عن غرض مفقود
        </Button>
      ) : null}
      {ride.status==='requested'?<CustomerRideOffers key={`${scope}:${ride.id}`} ride={ride} client={client} session={session}
        onUpdated={onUpdated} busy={busy}/>:null}
      {ride.status === 'requested' || ride.status === 'assigned' ? (
        cancelReview?.id === ride.id && cancelReview.revision === ride.revision ? (
          <Stack gap="xs">
            <Body>هل تريد تأكيد إلغاء هذه الرحلة؟</Body>
            <Body color="muted">لن تُضاف رسوم إلغاء تلقائية.</Body>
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
