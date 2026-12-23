import { Button, Field, Row } from '@bthwani/ui-expo/components';
import type { LocationPinPickerProps } from './location-pin-types';

export function LocationPinFields({ latitude, longitude, latitudeLabel, longitudeLabel, disabled, onSelect }: LocationPinPickerProps) {
  return <Row gap="sm" flexWrap="wrap">
    <Field label={latitudeLabel} value={latitude} onChangeText={value => onSelect(value, longitude)} keyboardType="decimal-pad" maxLength={12} disabled={disabled} />
    <Field label={longitudeLabel} value={longitude} onChangeText={value => onSelect(latitude, value)} keyboardType="decimal-pad" maxLength={12} disabled={disabled} />
    {latitude||longitude?<Button compact variant="secondary" disabled={disabled} onPress={()=>onSelect('','')}>حذف نقطة الموقع</Button>:null}
  </Row>;
}
