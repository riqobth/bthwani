import Feather from '@expo/vector-icons/Feather';
import {
  type Ride,
  type RideStatus,
  type RideVehicleClass,
  type TransitionCaptainRideInput,
} from '@bthwani/api-client';
import {
  Badge,
  Banner,
  Body,
  Button,
  EmptyState,
  ItemTitle,
  Row,
  SectionTitle,
  Stack,
} from '@bthwani/ui-expo/components';
import type {Commit} from '@bthwani/ui-expo/delivery-board';
import { useDesignTheme } from '@bthwani/ui-expo/theme';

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
  requested: { action: 'accept', label: 'قبول الرحلة' },
  assigned: { action: 'arrive', label: 'وصلت لنقطة الانطلاق' },
  arrived: { action: 'start', label: 'بدء الرحلة' },
  in_progress: { action: 'complete', label: 'إكمال الرحلة' },
};

type Props = {
  rides: Ride[];
  busy: boolean;
  commit: Commit;
};

export function CaptainRidesPanel({rides, busy, commit}: Props) {
  const theme = useDesignTheme();
  const mine = rides.filter(r => r.status === 'assigned' || r.status === 'arrived' || r.status === 'in_progress');
  const openRequests = rides.filter(r => r.status === 'requested');
  const history = rides.filter(r => r.status === 'completed' || r.status === 'cancelled');

  function transition(ride: Ride, action: TransitionCaptainRideInput['action']) {
    commit(async (client, session) => {
      const updated = await client.transitionCaptainRide(session, ride.id, {revision: ride.revision, action});
      return `تم تحديث حالة الرحلة #${updated.id} إلى «${statusMeta[updated.status].label}».`;
    }, 'تغيّرت حالة الرحلة أو لم تعد متاحة. راجع القائمة المحدّثة.');
  }

  function renderRide(ride: Ride) {
    const step = nextAction[ride.status];
    return (
      <Stack key={ride.id} gap="xs" padding="md" borderWidth={1} borderColor="border" radius="control">
        <Row alignItems="center" justifyContent="space-between" gap="sm" flexWrap="wrap">
          <ItemTitle>{`رحلة #${ride.id}`}</ItemTitle>
          <Row gap="xs" flexWrap="wrap">
            <Badge tone="neutral">{classLabels[ride.vehicleClass]}</Badge>
            <Badge tone={statusMeta[ride.status].tone}>{statusMeta[ride.status].label}</Badge>
          </Row>
        </Row>
        <Body size="caption" color="muted">{`من: ${ride.pickupAddress}`}</Body>
        <Body size="caption" color="muted">{`إلى: ${ride.dropoffAddress}`}</Body>
        {step ? (
          <Button
            compact
            variant={ride.status === 'requested' ? 'primary' : 'tonal'}
            disabled={busy}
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
      <SectionTitle>رحلات الركاب</SectionTitle>
          <Stack background="surface" borderWidth={1} borderColor="border" radius="card" padding="lg" gap="md">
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
          </Stack>
          <Stack background="surface" borderWidth={1} borderColor="border" radius="card" padding="lg" gap="md">
            <SectionTitle>طلبات الرحلات المتاحة</SectionTitle>
            {openRequests.length === 0 ? (
              <EmptyState
                icon={<Feather name="inbox" size={24} color={theme.accent} />}
                role="status"
                title="لا توجد طلبات رحلات جديدة الآن."
              />
            ) : (
              openRequests.map(renderRide)
            )}
          </Stack>
          {history.length ? <Stack background="surface" borderWidth={1} borderColor="border" radius="card" padding="lg" gap="md">
            <SectionTitle>سجل الرحلات</SectionTitle>
            {history.map(renderRide)}
          </Stack> : null}
    </Stack>
  );
}
