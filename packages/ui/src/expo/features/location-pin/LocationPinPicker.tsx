import { LocationPinFields } from './LocationPinFields';

import type { LocationPinPickerProps } from './location-pin-types';
import {localSimulation,syntheticLocation} from '../../development/local-simulation';
import {Button,Stack} from '../../components/primitives';

// Web keeps manual entry until a qualified web map integration is available.
export function LocationPinPicker(props: LocationPinPickerProps) {
  if(localSimulation)return <Stack gap="xs">
    <Button variant="secondary" disabled={props.disabled}
      onPress={()=>props.onSelect(String(syntheticLocation.latitude),String(syntheticLocation.longitude))}>
      استخدام نقطة تجريبية
    </Button>
    <LocationPinFields {...props}/>
  </Stack>;
  return <LocationPinFields {...props} />;
}
