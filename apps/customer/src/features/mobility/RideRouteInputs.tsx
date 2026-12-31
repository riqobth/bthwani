import type { RideVehicleClass } from '@bthwani/api-client';
import { Button, Field, Row, Stack } from '@bthwani/ui/components';
import type { TransportLocation } from '../transport/transport-locations';

const classLabels: Record<RideVehicleClass, string> = {
  economy: 'اقتصادية',
  comfort: 'مريحة',
  motorcycle: 'دراجة نارية',
};
const classOptions: RideVehicleClass[] = ['economy', 'comfort', 'motorcycle'];

export function RideRouteInputs({
  pickup,
  dropoff,
  vehicleClass,
  setVehicleClass,
  disabled,
  onChangeLocation,
}: {
  pickup: TransportLocation;
  dropoff: TransportLocation;
  vehicleClass: RideVehicleClass;
  setVehicleClass: (value: RideVehicleClass) => void;
  disabled: boolean;
  onChangeLocation: (side: 'pickup' | 'dropoff', areaId: number | undefined, address: string) => void;
}) {
  return (
    <Stack gap="xs" padding="sm" background="surface" borderColor="border" borderWidth={1} radius="card">
      <Field
        accessibilityLabel="موقع الانطلاق"
        placeholder="من أين تنطلق؟"
        value={pickup.address}
        onChangeText={address => onChangeLocation('pickup', pickup.areaId, address)}
        maxLength={240}
        disabled={disabled}
      />
      <Field
        accessibilityLabel="الوجهة"
        placeholder="إلى أين تريد الذهاب؟"
        value={dropoff.address}
        onChangeText={address => onChangeLocation('dropoff', dropoff.areaId, address)}
        maxLength={240}
        disabled={disabled}
      />
      <Row gap="xs" flexWrap="wrap">
        {classOptions.map(option => (
          <Button
            key={option}
            compact
            selected={vehicleClass === option}
            variant={vehicleClass === option ? 'tonal' : 'secondary'}
            disabled={disabled}
            onPress={() => setVehicleClass(option)}
          >
            {classLabels[option]}
          </Button>
        ))}
      </Row>
    </Stack>
  );
}
