import { AppleMaps, GoogleMaps } from 'expo-maps';
import { Platform, View } from 'react-native';
import { radii } from '@bthwani/design-system';
import type { MapCoordinate } from './TaskMap';
import { Body, Stack } from '@bthwani/ui/components';
import { localSimulation } from '@bthwani/ui/local-simulation';

export function TaskMap({ coordinate }: { coordinate: MapCoordinate }) {
  const cameraPosition = { coordinates: coordinate, zoom: 15 };
  const markers = [{ coordinates: coordinate, title: localSimulation ? 'موقع تجريبي' : 'موقعي عند التحديث' }];
  const style = { height: 240, width: '100%' as const };
  return <Stack gap="xs">
    <View style={{ borderRadius: radii.card, overflow: 'hidden' }}>
      {Platform.OS === 'android'
        ? <GoogleMaps.View style={style} cameraPosition={cameraPosition} markers={markers} />
        : <AppleMaps.View style={style} cameraPosition={cameraPosition} markers={markers} />}
    </View>
    {localSimulation ? <Body size="caption" color="muted">{`موقع تجريبي · ${coordinate.latitude.toFixed(5)}, ${coordinate.longitude.toFixed(5)}`}</Body> : null}
  </Stack>;
}
