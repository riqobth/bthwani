import { useState } from 'react';
import { AppleMaps, GoogleMaps } from 'expo-maps';
import { Platform, StyleSheet, View, useWindowDimensions } from 'react-native';
import { parseCoordinatePairInput } from '@bthwani/api-client';
import { Body, Button, Row, Stack } from '@bthwani/ui/components';
import { radii, spacing } from '@bthwani/design-system';
import { useDesignTheme } from '@bthwani/ui/theme';
import { syntheticLocation } from '@bthwani/ui/local-simulation';
import type { TransportLocation } from '../transport/transport-locations';
import { RideRouteInputs } from './RideRouteInputs';
import { rideMapCameraCenter, type RideMapCoordinate } from './ride-map';

type RideStop = 'pickup' | 'intermediate' | 'dropoff';

type Props = {
  pickup: TransportLocation;
  intermediate: TransportLocation;
  dropoff: TransportLocation;
  intermediateEnabled: boolean;
  disabled: boolean;
  vehicleClass: import('@bthwani/api-client').RideVehicleClass;
  setVehicleClass: (value: import('@bthwani/api-client').RideVehicleClass) => void;
  onChangeLocation: (side: 'pickup' | 'dropoff', areaId: number | undefined, address: string) => void;
  onSetPickupPin: (latitude: string, longitude: string) => void;
  onSetIntermediatePin: (latitude: string, longitude: string) => void;
  onSetDropoffPin: (latitude: string, longitude: string) => void;
  requestDisabled: boolean;
  requestLabel: string;
  onRequest: () => void;
  onOpenDetails: () => void;
};

function coordinateOf(location: TransportLocation): RideMapCoordinate | undefined {
  const parsed = parseCoordinatePairInput(location.latitude, location.longitude);
  if (parsed === 'invalid' || parsed.lat === null || parsed.lng === null) return undefined;
  return { latitude: parsed.lat, longitude: parsed.lng };
}

export function RideRouteMap({
  pickup,
  intermediate,
  dropoff,
  intermediateEnabled,
  disabled,
  vehicleClass,
  setVehicleClass,
  onChangeLocation,
  onSetPickupPin,
  onSetIntermediatePin,
  onSetDropoffPin,
  requestDisabled,
  requestLabel,
  onRequest,
  onOpenDetails,
}: Props) {
  const theme = useDesignTheme();
  const { height } = useWindowDimensions();
  const mapHeight = Math.max(520, height - 130);
  const [activeStop, setActiveStop] = useState<RideStop>('pickup');
  const [mapEnabled, setMapEnabled] = useState(false);
  const [pendingPoint, setPendingPoint] = useState<RideMapCoordinate>();

  const pickupPoint = coordinateOf(pickup);
  const intermediatePoint = intermediateEnabled ? coordinateOf(intermediate) : undefined;
  const dropoffPoint = coordinateOf(dropoff);
  const routePoints = [pickupPoint, intermediatePoint, dropoffPoint].filter(
    (point): point is RideMapCoordinate => point !== undefined,
  );
  const camera = rideMapCameraCenter(
    mapEnabled ? routePoints : [],
    syntheticLocation,
  );
  const activeLabel = activeStop === 'pickup' ? 'الانطلاق' : activeStop === 'intermediate' ? 'الوقفة' : 'الوصول';

  function choosePoint(latitude: number | undefined, longitude: number | undefined) {
    if (!mapEnabled || disabled || latitude === undefined || longitude === undefined) return;
    setPendingPoint({ latitude, longitude });
  }

  function confirmPoint() {
    if (!pendingPoint || disabled) return;
    const latitude = pendingPoint.latitude.toFixed(7);
    const longitude = pendingPoint.longitude.toFixed(7);
    if (activeStop === 'pickup') onSetPickupPin(latitude, longitude);
    else if (activeStop === 'intermediate') onSetIntermediatePin(latitude, longitude);
    else onSetDropoffPin(latitude, longitude);
    setPendingPoint(undefined);
  }

  const markers = mapEnabled
    ? [
        pickupPoint ? { id: 'pickup', coordinates: pickupPoint, title: 'الانطلاق' } : undefined,
        intermediatePoint ? { id: 'intermediate', coordinates: intermediatePoint, title: 'الوقفة الوسيطة' } : undefined,
        dropoffPoint ? { id: 'dropoff', coordinates: dropoffPoint, title: 'الوصول' } : undefined,
        pendingPoint ? { id: 'pending', coordinates: pendingPoint, title: `معاينة ${activeLabel}` } : undefined,
      ].filter((marker): marker is NonNullable<typeof marker> => marker !== undefined)
    : [];
  const mapProps = {
    style: StyleSheet.absoluteFill,
    cameraPosition: { coordinates: camera.coordinates, zoom: camera.zoom },
    markers,
    uiSettings: {
      scrollGesturesEnabled: mapEnabled && !disabled,
      zoomGesturesEnabled: mapEnabled && !disabled,
      rotateGesturesEnabled: false,
      tiltGesturesEnabled: false,
      compassEnabled: false,
      myLocationButtonEnabled: false,
    },
    ...(mapEnabled && !disabled ? { onMapClick: ({ coordinates }: { coordinates: { latitude?: number; longitude?: number } }) => choosePoint(coordinates.latitude, coordinates.longitude) } : {}),
  };

  return (
    <View testID="ride-route-map" style={{ height: mapHeight, width: '100%', position: 'relative', overflow: 'hidden', backgroundColor: theme.canvas }}>
      {Platform.OS === 'android' ? <GoogleMaps.View {...mapProps} /> : <AppleMaps.View {...mapProps} />}
      <View pointerEvents="box-none" style={[StyleSheet.absoluteFill, { padding: spacing.sm, paddingTop: spacing.md, paddingBottom: spacing.md + 84, justifyContent: 'space-between' }]}>
        <View style={{ gap: spacing.sm, alignItems: 'stretch' }}>
          <RideRouteInputs pickup={pickup} dropoff={dropoff} vehicleClass={vehicleClass} setVehicleClass={setVehicleClass} disabled={disabled} onChangeLocation={onChangeLocation} />
          {!mapEnabled ? (
            <Stack gap="xs" padding="sm" background="surface" borderColor="border" borderWidth={1} radius="card">
              <Body size="caption" color="muted">عرض تقريبي لصنعاء. لا نطلب موقع الجهاز، ولن نرسل نقاط رحلتك قبل موافقتك.</Body>
              <Button compact variant="secondary" disabled={disabled} onPress={() => setMapEnabled(true)}>
                عرض نقاط الرحلة على الخريطة
              </Button>
            </Stack>
          ) : (
            <Stack gap="xs" padding="sm" background="surface" borderColor="border" borderWidth={1} radius="card">
              <Body size="caption" color="muted" role="status">حدّد {activeLabel} ثم المس الخريطة لمعاينة الدبوس.</Body>
              <Row gap="xs" flexWrap="wrap">
                <Button compact selected={activeStop === 'pickup'} variant={activeStop === 'pickup' ? 'tonal' : 'secondary'} disabled={disabled} onPress={() => { setActiveStop('pickup'); setPendingPoint(undefined); }}>
                  انطلاق
                </Button>
                {intermediateEnabled ? (
                  <Button compact selected={activeStop === 'intermediate'} variant={activeStop === 'intermediate' ? 'tonal' : 'secondary'} disabled={disabled} onPress={() => { setActiveStop('intermediate'); setPendingPoint(undefined); }}>
                    وقفة
                  </Button>
                ) : null}
                <Button compact selected={activeStop === 'dropoff'} variant={activeStop === 'dropoff' ? 'tonal' : 'secondary'} disabled={disabled} onPress={() => { setActiveStop('dropoff'); setPendingPoint(undefined); }}>
                  وصول
                </Button>
              </Row>
            </Stack>
          )}
        </View>
        {pendingPoint ? (
          <Stack gap="xs" padding="sm" background="surface" borderColor="border" borderWidth={1} radius="card">
            <Body size="caption" color="muted">المعاينة لا تغيّر العنوان حتى تعتمد الدبوس.</Body>
            <Row gap="xs" flexWrap="wrap">
              <Button compact variant="primary" disabled={disabled} onPress={confirmPoint}>اعتماد دبوس {activeLabel}</Button>
              <Button compact variant="secondary" disabled={disabled} onPress={() => setPendingPoint(undefined)}>إلغاء</Button>
            </Row>
          </Stack>
        ) : (
          <Stack gap="xs" padding="xs" background="surface" borderColor="border" borderWidth={1} radius="card">
            <Row gap="xs" flexWrap="wrap">
              <Button compact variant="secondary" disabled={disabled} onPress={onOpenDetails}>تفاصيل الرحلة</Button>
              <Button compact flex={1} variant="primary" disabled={requestDisabled} onPress={onRequest}>{requestLabel}</Button>
            </Row>
          </Stack>
        )}
      </View>
    </View>
  );
}
