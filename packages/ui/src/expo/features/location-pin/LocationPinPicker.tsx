import { useEffect, useRef, useState } from 'react';
import { LocationPinFields } from './LocationPinFields';
import { DevicePositionButton } from './DevicePositionButton';

import type { LocationPinPickerProps } from './location-pin-types';
import {localSimulation} from '../../development/local-simulation';
import {Button,Stack} from '../../components/primitives';

// Web keeps manual entry until a qualified web map integration is available.
export function LocationPinPicker(props: LocationPinPickerProps) {
  const [manual, setManual] = useState(false);
  const previousLocationKey = useRef(props.locationKey);
  const locationLabel = props.label.replace(/^تحديد /, '');
  useEffect(() => {
    if (previousLocationKey.current === props.locationKey) return;
    previousLocationKey.current = props.locationKey;
    setManual(false);
  }, [props.locationKey]);
  if (localSimulation) return <Stack gap="xs">
    <DevicePositionButton disabled={props.disabled}
      label={`استخدام ${locationLabel} الحالي`}
      deniedMessage={`لم يُسمح باستخدام الموقع. أدخل ${locationLabel} يدويًا للمتابعة.`}
      onLocation={point => {
        props.onSelect(String(point.latitude), String(point.longitude));
        props.onComplete?.();
      }} />
    {manual ? <LocationPinFields {...props} /> : <Button compact variant="ghost" disabled={props.disabled} onPress={() => setManual(true)}>
      {props.latitude || props.longitude ? `تعديل ${locationLabel} يدويًا` : `إدخال ${locationLabel} يدويًا`}
    </Button>}
  </Stack>;
  return <Stack gap="xs">
    <DevicePositionButton disabled={props.disabled}
      label={`استخدام ${locationLabel} الحالي`}
      deniedMessage={`لم يُسمح باستخدام الموقع. أدخل ${locationLabel} يدويًا للمتابعة.`}
      onLocation={point => {
        props.onSelect(String(point.latitude), String(point.longitude));
        props.onComplete?.();
      }} />
    {manual ? <LocationPinFields {...props} /> : <Button variant="secondary" disabled={props.disabled} onPress={() => setManual(true)}>
      {props.latitude || props.longitude ? `تعديل ${locationLabel} يدويًا` : `إدخال ${locationLabel} يدويًا`}
    </Button>}
  </Stack>;
}
