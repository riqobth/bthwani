import { Body } from '@bthwani/ui-expo/components';

export type MapCoordinate = { latitude: number; longitude: number };

// Web has no Expo Maps native view.
export function TaskMap({ coordinate }: { coordinate: MapCoordinate }) {
  return <Body direction="ltr">{coordinate.latitude.toFixed(5)}, {coordinate.longitude.toFixed(5)}</Body>;
}
