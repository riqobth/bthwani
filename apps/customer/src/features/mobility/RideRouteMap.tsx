import { Banner, Body, Button, Card, SectionTitle, Stack } from '@bthwani/ui/components';
import type { RideVehicleClass } from '@bthwani/api-client';
import type { TransportLocation } from '../transport/transport-locations';
import { RideRouteInputs } from './RideRouteInputs';

type Props = {
  pickup: TransportLocation;
  intermediate: TransportLocation;
  dropoff: TransportLocation;
  intermediateEnabled: boolean;
  disabled: boolean;
  vehicleClass: RideVehicleClass;
  setVehicleClass: (value: RideVehicleClass) => void;
  onChangeLocation: (side: 'pickup' | 'dropoff', areaId: number | undefined, address: string) => void;
  onSetPickupPin: (latitude: string, longitude: string) => void;
  onSetIntermediatePin: (latitude: string, longitude: string) => void;
  onSetDropoffPin: (latitude: string, longitude: string) => void;
  requestDisabled: boolean;
  requestLabel: string;
  onRequest: () => void;
  onOpenDetails: () => void;
  onOpenHistory: () => void;
};

export function RideRouteMap({ pickup, dropoff, vehicleClass, setVehicleClass, disabled, onChangeLocation, requestDisabled, requestLabel, onRequest, onOpenDetails, onOpenHistory }: Props) {
  return (
    <Stack gap="sm" testID="ride-route-map-web-fallback">
      <RideRouteInputs pickup={pickup} dropoff={dropoff} vehicleClass={vehicleClass} setVehicleClass={setVehicleClass} disabled={disabled} onChangeLocation={onChangeLocation} />
      <Card elevated>
      <Stack gap="sm">
        <SectionTitle>خريطة الرحلة</SectionTitle>
        <Banner tone="info">
          الخريطة التفاعلية غير مهيأة على الويب حاليًا. أدخل عنواني الانطلاق والوصول، ويمكنك إدخال الإحداثيات يدويًا عند الحاجة.
        </Banner>
        <Body size="caption" color="muted">
          لم نستخدم مفتاح خرائط مخصصًا لصفحة العميل. تبقى مراجعة الرحلة وإرسالها متاحة من هذه الصفحة.
        </Body>
        <Button compact variant="secondary" disabled={disabled} onPress={onOpenDetails}>تفاصيل الرحلة</Button>
        <Button compact variant="ghost" disabled={disabled} onPress={onOpenHistory}>سجل الرحلات</Button>
        <Button variant="primary" disabled={requestDisabled} onPress={onRequest}>{requestLabel}</Button>
      </Stack>
      </Card>
    </Stack>
  );
}
