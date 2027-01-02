import { useEffect, useRef, useState } from 'react';
import * as Location from 'expo-location';
import { Banner, Body, Button, Card, Row } from '@bthwani/ui/components';
import { TaskMap, type MapCoordinate } from './TaskMap';
import {localSimulation,syntheticLocation} from '@bthwani/ui/local-simulation';

export function TaskLocation() {
  const [coordinate, setCoordinate] = useState<MapCoordinate>();
  const [message, setMessage] = useState('');
  const [loading, setLoading] = useState(false);
  const alive = useRef(true);
  const running = useRef(false);
  useEffect(() => {
    alive.current = true;
    return () => { alive.current = false; };
  }, []);

  async function locate() {
    if (running.current) return;
    running.current = true;
    setLoading(true);
    setMessage('');
    setCoordinate(undefined);
    try {
      if(localSimulation){setCoordinate(syntheticLocation);return;}
      const permission = await Location.requestForegroundPermissionsAsync();
      if (!alive.current) return;
      if (permission.status !== 'granted') {
        setMessage('لم يُسمح بالوصول إلى الموقع. يمكنك تعديل الإذن من إعدادات الجهاز.');
        return;
      }
      const position = await Location.getCurrentPositionAsync({ accuracy: Location.Accuracy.Balanced });
      if (!alive.current) return;
      const { latitude, longitude } = position.coords;
      if (!Number.isFinite(latitude) || !Number.isFinite(longitude) ||
          Math.abs(latitude) > 90 || Math.abs(longitude) > 180) throw new Error('location');
      setCoordinate({ latitude, longitude });
    } catch {
      if (alive.current) setMessage('تعذّر تحديد الموقع. تحقق من تشغيل خدمات الموقع وأعد المحاولة.');
    } finally {
      running.current = false;
      if (alive.current) setLoading(false);
    }
  }

  return <Card gap="xs" padding="sm">
    <Row alignItems="center" justifyContent="space-between" gap="sm" flexWrap="wrap">
      <Body size="caption" color="muted">{localSimulation?'معاينة الموقع التجريبي على الخريطة.':'اعرض موقعك الحالي على الخريطة عند الطلب.'}</Body>
      <Button compact disabled={loading} onPress={() => void locate()}>{loading ? 'جارٍ التحديد…' :
       localSimulation?'عرض موقع تجريبي':coordinate ? 'تحديث موقعي' : 'عرض موقعي'}</Button>
    </Row>
    {message ? <Banner tone="warning" role="status">{message}</Banner> : null}
    {coordinate ? <>
      <TaskMap coordinate={coordinate} />
      <Button compact variant="ghost" onPress={() => setCoordinate(undefined)}>إخفاء الموقع</Button>
    </> : null}
  </Card>;
}
