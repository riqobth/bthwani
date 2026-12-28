import { useCallback, useEffect, useState } from 'react';
import type { RegisteredVehicle, Session, productClient } from '@bthwani/api-client';
import { Banner, Body, Button, Card, Row, SectionTitle, SkeletonCard, Stack } from '@bthwani/ui/components';
import { MaintenanceReminder } from './MaintenanceReminder';
import { VehicleAssignmentPanel } from './VehicleAssignmentPanel';
import { VehicleInspectionsPanel } from './VehicleInspectionsPanel';
import { VehicleRegistryPanel } from './VehicleRegistryPanel';

type Props = {
  client: ReturnType<typeof productClient>;
  session: Session;
  initialOpenReminder?: boolean;
};

export function VehiclePanel({ client, session, initialOpenReminder = false }: Props) {
  const [captainPersonId, setCaptainPersonId] = useState<number | null>(null);
  const [activeVehicle, setActiveVehicle] = useState<RegisteredVehicle | null>(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState('');

  const refresh = useCallback(async () => {
    setLoading(true);
    setError('');
    try {
      const [profile, page] = await Promise.all([
        client.me(session),
        client.captainVehicleRegistry(session),
      ]);
      setCaptainPersonId(profile.personId);
      const selectedId = page.selection?.vehicleId ?? null;
      const chosen =
        (selectedId !== null ? page.items.find((item) => item.id === selectedId) : undefined) ??
        page.items[0] ??
        null;
      setActiveVehicle(chosen);
    } catch {
      setError('تعذّر تحميل بيانات المركبة المسجلة.');
    } finally {
      setLoading(false);
    }
  }, [client, session]);

  useEffect(() => {
    void refresh();
  }, [refresh]);

  return (
    <Stack gap="lg" testID="captain-vehicle-panel">
      <VehicleRegistryPanel client={client} session={session} />
      <VehicleAssignmentPanel client={client} session={session} />
      {captainPersonId !== null ? (
        <MaintenanceReminder
          key={`reminder-${captainPersonId}`}
          client={client}
          session={session}
          captainPersonId={captainPersonId}
          initialOpen={initialOpenReminder}
        />
      ) : null}
      {loading ? (
        <Card padding="lg" gap="md">
          <SectionTitle>تقارير فحص المركبة</SectionTitle>
          <SkeletonCard lines={2} />
        </Card>
      ) : activeVehicle ? (
        <VehicleInspectionsPanel
          key={`inspections-${activeVehicle.id}`}
          client={client}
          session={session}
          vehicle={activeVehicle}
          onRefreshVehicle={refresh}
        />
      ) : error ? (
        <Card padding="lg" gap="sm">
          <Banner tone="warning" role="alert">{error}</Banner>
          <Row>
            <Button variant="secondary" onPress={() => void refresh()}>إعادة المحاولة</Button>
          </Row>
        </Card>
      ) : (
        <Card padding="lg" gap="xs">
          <SectionTitle>تقارير فحص المركبة</SectionTitle>
          <Body color="muted">سجّل مركبة في سجل المركبات لتتمكن من إضافة تقارير الفحص المرتبطة بها.</Body>
        </Card>
      )}
    </Stack>
  );
}
