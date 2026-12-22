import { useEffect, useRef, useState } from 'react';
import { AppleMaps, GoogleMaps } from 'expo-maps';
import { Platform } from 'react-native';
import { Body, Button, Row, Stack } from '@bthwani/ui-expo/components';
import { LocationPinFields } from './LocationPinFields';
import type { LocationPinPickerProps } from './location-pin-types';

type Point = { latitude: number; longitude: number };

function pointFromFields(latitude: string, longitude: string): Point | undefined {
  if (!latitude.trim() || !longitude.trim()) return undefined;
  const lat = Number(latitude);
  const lng = Number(longitude);
  if (!Number.isFinite(lat) || !Number.isFinite(lng) || Math.abs(lat) > 90 || Math.abs(lng) > 180) return undefined;
  return { latitude: lat, longitude: lng };
}

export function LocationPinPicker(props: LocationPinPickerProps) {
  const { label, disabled, latitude, longitude, locationKey, onSelect } = props;
  const previousLocation = useRef(locationKey);
  const [manual, setManual] = useState(false);
  const [open, setOpen] = useState(false);
  const [point, setPoint] = useState<Point>();
  const [center, setCenter] = useState<Point>({ latitude: 15.3694, longitude: 44.191 });
  useEffect(() => {
    if (previousLocation.current !== locationKey) {
      previousLocation.current = locationKey;
      setOpen(false);
      setPoint(undefined);
    }
  }, [locationKey]);
  if (!open) {
    return <Stack gap="xs"><Button variant="secondary" disabled={disabled} onPress={() => {
      const current = pointFromFields(latitude, longitude);
      setPoint(current);
      setCenter(current ?? { latitude: 15.3694, longitude: 44.191 });
      setOpen(true);
    }}>{label}</Button>
      <Button compact variant="secondary" disabled={disabled} onPress={() => setManual(!manual)}>
        {manual ? 'إخفاء الإحداثيات' : 'إدخال الإحداثيات يدويًا'}
      </Button>
      {manual ? <LocationPinFields {...props} /> : null}
    </Stack>;
  }
  const mapProps = {
    style: { height: 260, width: '100%' as const },
    cameraPosition: { coordinates: center, zoom: 13 },
    markers: point ? [{ coordinates: point, title: 'النقطة المختارة' }] : [],
    onMapClick: ({ coordinates }: { coordinates: { latitude?: number; longitude?: number } }) => {
      if (coordinates.latitude == null || coordinates.longitude == null) return;
      const selected = pointFromFields(String(coordinates.latitude), String(coordinates.longitude));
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
      }}>تأكيد النقطة</Button>
      <Button variant="secondary" onPress={() => setOpen(false)}>إلغاء</Button>
    </Row>
  </Stack>;
}
