import { CaptainRideDestinationChange } from './CaptainRideDestinationChange';
import {useState} from 'react';
import {CaptainRideSafety} from '../support/CaptainRideSafety';
import Feather from '@expo/vector-icons/Feather';
import {RecordedRatingAppeal} from '../support/RecordedRatingAppeal';
import {CaptainRideFareOffer} from './CaptainRideFareOffer';
import { DirectionsButton } from '../delivery/navigation/DirectionsButton';
import { rideDestination } from '../delivery/navigation/transport-directions';
import {
  formatMoney,
  type CaptainRide,
  type RideStatus,
  type RideVehicleClass,
  type TransitionCaptainRideInput,
  type Session,
  type productClient,
} from '@bthwani/api-client';
import {AssignedVehicleLabel} from '@bthwani/ui/assigned-vehicle';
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
} from '@bthwani/ui/components';
import {selectionReady,useAssignmentSelection,VehicleConfirmation} from '../fleet/AssignmentBinding';
import type {Commit} from '@bthwani/ui/delivery-board';
import { useDesignTheme } from '@bthwani/ui/theme';

const classLabels: Record<RideVehicleClass, string> = {
  economy: 'اقتصادية',
  comfort: 'مريحة',
  motorcycle: 'دراجة نارية',
};

const statusMeta: Record<RideStatus, { label: string; tone: 'warning' | 'accent' | 'success' | 'neutral' }> = {
  requested: { label: 'بانتظار كابتن', tone: 'warning' },
  assigned: { label: 'تم القبول', tone: 'accent' },
  arrived: { label: 'وصلت للانطلاق', tone: 'accent' },
  in_progress: { label: 'جارية', tone: 'accent' },
  completed: { label: 'مكتملة', tone: 'success' },
  cancelled: { label: 'ملغاة', tone: 'neutral' },
};

const nextAction: Partial<Record<RideStatus, { action: TransitionCaptainRideInput['action']; label: string }>> = {
  assigned: { action: 'arrive', label: 'وصلت لنقطة الانطلاق' },
  arrived: { action: 'start', label: 'بدء الرحلة' },
  in_progress: { action: 'complete', label: 'إكمال الرحلة' },
};

type Props = {
  rides: CaptainRide[];
  busy: boolean;
  commit: Commit;
  client: ReturnType<typeof productClient>;
  session: Session;
};

export function CaptainRidesPanel({rides, busy, commit, client, session}: Props) {
  const theme = useDesignTheme();
  const [safety,setSafety]=useState<number|undefined>();
  const {selection,refresh}=useAssignmentSelection(client,session,rides);
  const mine = rides.filter(r => r.status === 'assigned' || r.status === 'arrived' || r.status === 'in_progress');
  const openRequests = rides.filter(r => r.status === 'requested');
  const history = rides.filter(r => r.status === 'completed' || r.status === 'cancelled');

  function transition(ride: CaptainRide, action: TransitionCaptainRideInput['action']) {
    commit(async (client, session) => {
      const updated = await client.transitionCaptainRide(session, ride.id, {
        revision: ride.revision,
        action,
      }).catch((error:unknown)=>{refresh();throw error;});
      return `تم تحديث حالة الرحلة #${updated.id} إلى «${statusMeta[updated.status].label}».`;
    }, 'تغيّرت حالة الرحلة أو المركبة المختارة. راجع القائمة المحدّثة وتأكد من اختيار مركبة موثقة.');
  }

  function renderRide(ride: CaptainRide) {
    const step = nextAction[ride.status];
    const destination = rideDestination(ride);
    return (
      <Stack key={ride.id} testID={`captain-ride-${ride.id}`} gap="xs" padding="md" borderWidth={1} borderColor="border" radius="control">
        <Row alignItems="center" justifyContent="space-between" gap="sm" flexWrap="wrap">
          <ItemTitle>{`رحلة #${ride.id}`}</ItemTitle>
          <Row gap="xs" flexWrap="wrap">
            <Badge tone="neutral">{classLabels[ride.vehicleClass]}</Badge>
            <Badge tone={statusMeta[ride.status].tone}>{statusMeta[ride.status].label}</Badge>
          </Row>
        </Row>
        <AssignedVehicleLabel vehicle={'assignedVehicle' in ride?ride.assignedVehicle:undefined}/>
        <Body size="caption" color="muted">{`من: ${'pickupAddress' in ride ? ride.pickupAddress : ride.pickupAreaName ?? `منطقة #${ride.pickupAreaId}`}`}</Body>
        {'intermediateAreaId' in ride && ride.intermediateAreaId != null ? (
          <Body size="caption" color="muted">{`وقفة وسيطة في: ${ride.intermediateAreaName ?? `منطقة #${ride.intermediateAreaId}`}`}</Body>
        ) : null}
        {'pickupAccessNote' in ride && ride.pickupAccessNote ? (
          <Body size="caption" color="muted">{`تفاصيل الانطلاق: ${ride.pickupAccessNote}`}</Body>
        ) : null}
        {'pickupLatitude' in ride && ride.pickupLatitude != null && ride.pickupLongitude != null ? (
          <Body size="caption" color="muted">{`إحداثيات الانطلاق: ${ride.pickupLatitude.toFixed(5)}, ${ride.pickupLongitude.toFixed(5)}`}</Body>
        ) : null}
        {'intermediateStop' in ride && ride.intermediateStop ? <>
          <Body size="caption" color="muted">{`وقفة وسيطة: ${ride.intermediateStop.address}`}</Body>
          {ride.intermediateStop.accessNote ? <Body size="caption" color="muted">{`تفاصيل الوقفة: ${ride.intermediateStop.accessNote}`}</Body> : null}
          {ride.status === 'in_progress' && ride.intermediateStop.latitude != null && ride.intermediateStop.longitude != null ?
            <DirectionsButton context={`ride:${ride.id}:stop:${ride.revision}`}
              destination={`${ride.intermediateStop.latitude},${ride.intermediateStop.longitude}`}
              busy={busy} label="الاتجاهات إلى الوقفة الوسيطة" /> : null}
        </> : null}
        <Body size="caption" color="muted">{`إلى: ${'dropoffAddress' in ride ? ride.dropoffAddress : ride.dropoffAreaName ?? `منطقة #${ride.dropoffAreaId}`}`}</Body>
        {'dropoffAccessNote' in ride && ride.dropoffAccessNote ? (
          <Body size="caption" color="muted">{`تفاصيل الوصول: ${ride.dropoffAccessNote}`}</Body>
        ) : null}
        {'dropoffLatitude' in ride && ride.dropoffLatitude != null && ride.dropoffLongitude != null ? (
          <Body size="caption" color="muted">{`إحداثيات الوصول: ${ride.dropoffLatitude.toFixed(5)}, ${ride.dropoffLongitude.toFixed(5)}`}</Body>
        ) : null}
        {'fareMinor' in ride && ride.fareMinor != null && ride.fareCurrency ? (
          <Body emphasis="strong">{`الأجرة: ${formatMoney(ride.fareMinor, ride.fareCurrency)}`}</Body>
        ) : null}
        {ride.status === 'in_progress' && 'destinationChange' in ride && ride.destinationChange ?
          <CaptainRideDestinationChange key={ride.destinationChange.id} ride={ride} busy={busy} commit={commit} /> : null}
        {ride.status==='completed'&&'rating' in ride&&ride.rating!=null?
          <RecordedRatingAppeal key={ride.id+':rating'} kind="ride" id={ride.id} score={ride.rating} client={client} session={session}/>:null}
        {destination ? <DirectionsButton context={`ride:${ride.id}:${ride.status}:${destination}`}
          destination={destination} busy={busy} label={`الاتجاهات إلى ${ride.status === 'assigned' || ride.status === 'arrived' ? 'نقطة الانطلاق' : 'الوجهة'}`} /> : null}
        {ride.status==='requested'&&'offerEstimateMinor' in ride?
          <CaptainRideFareOffer key={ride.id} ride={ride} busy={busy} ready={selectionReady(selection)}
           binding={selection.status==='ready'?selection.binding:undefined} commit={commit} refresh={refresh}/>:null}
        {ride.status!=='requested'?<Button compact variant="secondary" disabled={busy} onPress={()=>setSafety(ride.id)}>
          {ride.status==='completed'||ride.status==='cancelled'?'متابعة بلاغ السلامة':'مساعدة السلامة'}
        </Button>:null}
        {safety===ride.id?<CaptainRideSafety client={client} session={session} rideId={ride.id}
          active={mine.some(r=>r.id===ride.id)} onClose={()=>setSafety(undefined)}/>:null}
        {step ? (
          <Button
            compact
            variant={ride.status === 'requested' ? 'primary' : 'tonal'}
            disabled={busy||(ride.status==='requested'&&!selectionReady(selection))}
            onPress={() => transition(ride, step.action)}
          >
            {step.label}
          </Button>
        ) : null}
      </Stack>
    );
  }

  return (
    <Stack gap="lg" testID="captain-rides-panel">
      <Button variant="secondary" disabled={busy} onPress={()=>setSafety(0)}>بلاغات السلامة</Button>
      {safety===0?<CaptainRideSafety client={client} session={session}
       active={false} onClose={()=>setSafety(undefined)}/>:null}
      <Row gap="md" flexWrap="wrap">
        <MetricTile label="رحلاتي الحالية" value={mine.length} tone={mine.length > 0 ? 'accent' : 'neutral'} />
        <MetricTile label="طلبات متاحة" value={openRequests.length} tone={openRequests.length > 0 ? 'warning' : 'neutral'} />
        <MetricTile label="السجل" value={history.length} tone="neutral" />
      </Row>
      <Card elevated={mine.length > 0}>
        <SectionTitle>رحلاتي الحالية</SectionTitle>
        {mine.length === 0 ? (
          <EmptyState
            icon={<Feather name="navigation" size={24} color={theme.accent} />}
            role="status"
            title="لا توجد رحلات مقبولة حاليًا."
          />
        ) : (
          mine.map(renderRide)
        )}
      </Card>
      <Card>
        <SectionTitle>طلبات الرحلات المتاحة</SectionTitle>
        {openRequests.length?<VehicleConfirmation selection={selection} refresh={refresh}/>:null}
        {openRequests.length === 0 ? (
          <EmptyState
            icon={<Feather name="inbox" size={24} color={theme.accent} />}
            role="status"
            title="لا توجد طلبات رحلات جديدة الآن."
          />
        ) : (
          openRequests.map(renderRide)
        )}
      </Card>
      {history.length ? (
        <Card>
          <SectionTitle>سجل الرحلات</SectionTitle>
          {history.map(renderRide)}
        </Card>
      ) : null}
    </Stack>
  );
}
