import { AppleMaps, GoogleMaps } from 'expo-maps';
import { Platform } from 'react-native';
import type { MapCoordinate } from './TaskMap';

export function TaskMap({ coordinate }: { coordinate: MapCoordinate }) {
  const cameraPosition = { coordinates: coordinate, zoom: 15 };
  const markers = [{ coordinates: coordinate, title: 'موقعي عند التحديث' }];
  const style = { height: 260, width: '100%' as const };
  return Platform.OS === 'android'
    ? <GoogleMaps.View style={style} cameraPosition={cameraPosition} markers={markers} />
    : <AppleMaps.View style={style} cameraPosition={cameraPosition} markers={markers} />;
}
