import { useEffect, useRef, useState } from 'react';
import { AppleMaps, GoogleMaps } from 'expo-maps';
import { Platform } from 'react-native';
import { Body, Button, Row, Stack } from '../../components/primitives';
import { parseCoordinatePairInput } from '@bthwani/api-client';
import { LocationPinFields } from './LocationPinFields';
import type { LocationPinPickerProps } from './location-pin-types';
import { localSimulation, syntheticLocation } from '../../development/local-simulation';
import { DevicePositionButton } from './DevicePositionButton';

type Point = { latitude: number; longitude: number };

function pointFromFields(latitude: string, longitude: string): Point | undefined {
  const pair = parseCoordinatePairInput(latitude, longitude);
  if (pair === 'invalid' || pair.lat === null || pair.lng === null) return undefined;
  return { latitude: pair.lat, longitude: pair.lng };
}

export function LocationPinPicker(props: LocationPinPickerProps) {
  if (localSimulation) return <Stack gap="xs">
    <Body color="muted">الموقع تجريبي ويمكن تعديل الإحداثيات يدويًا.</Body>
    <Button variant="secondary" disabled={props.disabled}
      onPress={() => {
        props.onSelect(String(syntheticLocation.latitude), String(syntheticLocation.longitude));
        props.onComplete?.();
      }}>
      استخدام نقطة تجريبية
    </Button>
    <LocationPinFields {...props} />
  </Stack>;
  return <DeviceLocationPinPicker {...props} />;
}

function DeviceLocationPinPicker(props: LocationPinPickerProps) {
  const { label, disabled, latitude, longitude, locationKey, onSelect } = props;
  const previousLocation = useRef(locationKey);
  const locationLabel = label.replace(/^تحديد /, '');
  const [manual, setManual] = useState(false);
  const [open, setOpen] = useState(props.openMapInitially ?? false);
  const [point, setPoint] = useState<Point | undefined>(() =>
    props.openMapInitially ? pointFromFields(latitude, longitude) : undefined);
  const [center, setCenter] = useState<Point>(() =>
    (props.openMapInitially && pointFromFields(latitude, longitude)) || { latitude: 15.3694, longitude: 44.191 });
  useEffect(() => {
    if (previousLocation.current !== locationKey) {
      previousLocation.current = locationKey;
      setOpen(false);
      setPoint(undefined);
    }
  }, [locationKey]);
  if (!open) {
    return <Stack gap="xs">
      <DevicePositionButton disabled={disabled} label={`استخدام ${locationLabel} الحالي`}
        deniedMessage={`لم يُسمح باستخدام الموقع. اختر ${locationLabel} من الخريطة أو أدخله يدويًا.`}
        onLocation={current => {
          setPoint(current);
          setCenter(current);
          onSelect(current.latitude.toFixed(7), current.longitude.toFixed(7));
          props.onComplete?.();
        }} />
      <Button variant="secondary" disabled={disabled} onPress={() => {
      const current = pointFromFields(latitude, longitude);
      setPoint(current);
      setCenter(current ?? { latitude: 15.3694, longitude: 44.191 });
      setOpen(true);
    }}>{label}</Button>
      <Button compact variant="secondary" disabled={disabled} onPress={() => setManual(!manual)}>
        {manual ? 'إخفاء الإحداثيات' : 'إدخال الإحداثيات يدويًا'}
      </Button>
      {!manual&&(latitude||longitude)?<Button compact variant="secondary" disabled={disabled}
        onPress={()=>onSelect('','')}>حذف نقطة الموقع</Button>:null}
      {manual ? <LocationPinFields {...props} /> : null}
    </Stack>;
  }
  const mapProps = {
    style: { height: props.compactMap ? 180 : 260, width: '100%' as const },
    cameraPosition: { coordinates: center, zoom: 13 },
    markers: point ? [{ coordinates: point, title: 'النقطة المختارة' }] : [],
    onMapClick: ({ coordinates }: { coordinates: { latitude?: number; longitude?: number } }) => {
      if (coordinates.latitude == null || coordinates.longitude == null) return;
      const selected = pointFromFields(coordinates.latitude.toFixed(7), coordinates.longitude.toFixed(7));
      if (selected) setPoint(selected);
    },
  };
  return <Stack gap="sm">
    <Body>حرّك الخريطة واضغط على نقطة الموقع.</Body>
    {Platform.OS === 'android' ? <GoogleMaps.View {...mapProps} /> : <AppleMaps.View {...mapProps} />}
    <Row gap="sm" flexWrap="wrap">
      <Button variant="primary" disabled={disabled || !point} onPress={() => {
        if (!point) return;
        onSelect(point.latitude.toFixed(7), point.longitude.toFixed(7));
        setOpen(false);
        props.onComplete?.();
      }}>تأكيد النقطة</Button>
      <Button variant="secondary" onPress={() => { setOpen(false); props.onCancel?.(); }}>إلغاء</Button>
    </Row>
  </Stack>;
}
