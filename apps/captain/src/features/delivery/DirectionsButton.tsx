import { useState } from 'react';
import { Linking } from 'react-native';
import { Banner, Body, Button, Stack } from '@bthwani/ui-expo/components';
import { directionsUrl } from './mission-directions';
import {localSimulation} from '@bthwani/ui-expo/local-simulation';

type Props = { context: string; destination: string; label: string; busy: boolean };

function DirectionsPrompt({ destination, label, busy }: Props) {
  const [confirming, setConfirming] = useState(false);
  const [error, setError] = useState('');
  function open() {
    if (!confirming || busy || localSimulation) return;
    setConfirming(false);
    setError('');
    void Linking.openURL(directionsUrl(destination)).catch(() =>
      setError('تعذّر فتح الخرائط. يمكنك استخدام العنوان الظاهر في المهمة.'));
  }
  if(localSimulation)return <Body color="muted">الوجهة التجريبية · {destination}</Body>;
  return (
    <Stack gap="sm">
      {confirming ? <>
        <Body>سيُرسل عنوان الوجهة إلى خرائط Google لعرض الاتجاهات. هل تريد المتابعة؟</Body>
        <Button disabled={busy} onPress={open}>مشاركة العنوان وفتح الخرائط</Button>
        <Button variant="ghost" onPress={() => setConfirming(false)}>إلغاء</Button>
      </> : <Button variant="secondary" disabled={busy} onPress={() => { setError(''); setConfirming(true); }}>{label}</Button>}
      {error ? <Banner tone="warning" role="status">{error}</Banner> : null}
    </Stack>
  );
}

export function DirectionsButton(props: Props) {
  return <DirectionsPrompt key={props.context} {...props} />;
}
