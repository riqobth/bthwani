import { AppleMaps, GoogleMaps } from 'expo-maps';
import { Platform } from 'react-native';
import type { MapCoordinate } from './TaskMap';
import {Body} from '@bthwani/ui-expo/components';
import {localSimulation} from '@bthwani/ui-expo/local-simulation';

export function TaskMap({ coordinate }: { coordinate: MapCoordinate }) {
  if(localSimulation)return <Body>موقع تجريبي · {coordinate.latitude.toFixed(5)}, {coordinate.longitude.toFixed(5)}</Body>;
  const cameraPosition = { coordinates: coordinate, zoom: 15 };
  const markers = [{ coordinates: coordinate, title: 'موقعي عند التحديث' }];
  const style = { height: 260, width: '100%' as const };
  return Platform.OS === 'android'
    ? <GoogleMaps.View style={style} cameraPosition={cameraPosition} markers={markers} />
    : <AppleMaps.View style={style} cameraPosition={cameraPosition} markers={markers} />;
}
