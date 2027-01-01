import type { RideVehicleClass } from '@bthwani/api-client';
import type { ReactNode } from 'react';
import { Field, Row } from '@bthwani/ui/components';
import { Pressable, Text, View } from 'react-native';
import { controlMetrics, radii, spacing, themes } from '@bthwani/design-system';
import { useDesignTypography } from '@bthwani/ui/theme';
import type { TransportLocation } from '../transport/transport-locations';

const classLabels: Record<RideVehicleClass, string> = {
  economy: 'اقتصادية',
  comfort: 'مريحة',
  motorcycle: 'دراجة نارية',
};
const classOptions: RideVehicleClass[] = ['economy', 'comfort', 'motorcycle'];

export function RideMapButton({ children, selected = false, primary = false, disabled = false, flex, onPress }: {
  children: ReactNode;
  selected?: boolean;
  primary?: boolean;
  disabled?: boolean;
  flex?: number;
  onPress: () => void;
}) {
  const typeStyle = useDesignTypography();
  const fill = primary ? themes.dark.action : selected ? themes.dark.tint : themes.dark.glassSurface;
  const color = primary ? themes.dark.onAction : selected ? themes.dark.accent : themes.dark.onBrandMuted;
  return (
    <View style={flex === undefined ? undefined : { flex }}>
      <Pressable accessibilityRole="button" accessibilityState={{ selected, disabled }} disabled={disabled} onPress={onPress}
        style={({ pressed }) => ({ minHeight: controlMetrics.compactHeight, minWidth: 50, paddingHorizontal: spacing.sm,
          borderRadius: radii.pill, alignItems: 'center', justifyContent: 'center', borderWidth: 1,
          borderColor: selected ? themes.dark.accent : themes.dark.glassBorder,
          backgroundColor: disabled ? themes.dark.disabled : pressed ? themes.dark.brandActive : fill })}>
        <Text style={[typeStyle('caption'), { color: disabled ? themes.dark.disabledText : color, textAlign: 'center' }]}>{children}</Text>
      </Pressable>
    </View>
  );
}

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
    <View style={{ gap: spacing.xs, padding: spacing.sm, backgroundColor: themes.dark.glassSurface, borderColor: themes.dark.glassBorder, borderWidth: 1, borderRadius: radii.card }}>
      <Field
        compact
        background="brand"
        textColor="onBrand"
        accessibilityLabel="موقع الانطلاق"
        placeholder="من أين تنطلق؟"
        value={pickup.address}
        onChangeText={address => onChangeLocation('pickup', pickup.areaId, address)}
        maxLength={240}
        disabled={disabled}
      />
      <Field
        compact
        background="brand"
        textColor="onBrand"
        accessibilityLabel="الوجهة"
        placeholder="إلى أين تريد الذهاب؟"
        value={dropoff.address}
        onChangeText={address => onChangeLocation('dropoff', dropoff.areaId, address)}
        maxLength={240}
        disabled={disabled}
      />
      <Row gap="xs" flexWrap="wrap">
        {classOptions.map(option => (
          <RideMapButton
            key={option}
            selected={vehicleClass === option}
            disabled={disabled}
            onPress={() => setVehicleClass(option)}
          >
            {classLabels[option]}
          </RideMapButton>
        ))}
      </Row>
    </View>
  );
}
