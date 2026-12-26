import { LocationPinFields } from './LocationPinFields';

import type { LocationPinPickerProps } from './location-pin-types';

// Web keeps manual entry until a qualified web map integration is available.
export function LocationPinPicker(props: LocationPinPickerProps) {
  return <LocationPinFields {...props} />;
}
