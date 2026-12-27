import { useRef, useState } from 'react';
import { ServiceError, type ProductClient as Client, type Ride, type Session } from '@bthwani/api-client';
import { Body, Button, Row, Stack } from '@bthwani/ui-expo/components';

export function RideRating({
  ride,
  client,
  session,
  onUpdated,
  onDenied,
}: {
  ride: Ride;
  client: Client;
  session: Session;
  onUpdated: (ride: Ride) => void;
  onDenied: () => void;
}) {
  const [selected, setSelected] = useState<number>();
  const [saved, setSaved] = useState<number>();
  const [message, setMessage] = useState('');
  const [blocked, setBlocked] = useState(false);
  const [busy, setBusy] = useState(false);
  const sending = useRef(false);

  async function recover() {
    try {
      const page = await client.customerRideHistory(session, { id: ride.id });
      const current = [...page.active, ...page.items].find(item => item.id === ride.id);
      if (current?.status !== 'completed') throw new ServiceError(503);
      onUpdated(current);
      if (current.rating != null) setSaved(current.rating);
      setBlocked(false);
      setSelected(undefined);
      setMessage(
        current.rating != null
          ? 'تم التحقق من التقييم المحفوظ.'
          : 'لم يظهر تقييم محفوظ. اختر تقييمك مجددًا.',
      );
    } catch (error) {
      if (error instanceof ServiceError && [401, 403].includes(error.status)) onDenied();
      setBlocked(true);
      setMessage('تعذّر التحقق من التقييم. أعد التحقق قبل المحاولة.');
    }
  }

  async function submit() {
    if (sending.current || blocked || selected == null) return;
    sending.current = true;
    setBusy(true);
    setMessage('');
    try {
      const receipt = await client.rateCustomerRide(session, ride.id, selected);
      onUpdated(receipt);
      setSaved(selected);
      setSelected(undefined);
    } catch (error) {
      if (error instanceof ServiceError && [401, 403].includes(error.status)) onDenied();
      else await recover();
    } finally {
      sending.current = false;
      setBusy(false);
    }
  }

  return (
    <Stack gap="xs">
      {saved != null || ride.rating != null ? (
        <Body>{`تقييم الرحلة: ${saved ?? ride.rating} من 5`}</Body>
      ) : (
        <>
          <Body>قيّم الرحلة من 1 إلى 5</Body>
          <Row gap="xs" flexWrap="wrap">
            {[1, 2, 3, 4, 5].map(value => (
              <Button
                key={value}
                compact
                disabled={busy || blocked}
                selected={selected === value}
                variant={selected === value ? 'primary' : 'secondary'}
                onPress={() => {
                  setSelected(value);
                  setMessage('');
                }}
              >
                {String(value)}
              </Button>
            ))}
          </Row>
          {selected != null && !blocked ? (
            <Button disabled={busy} onPress={() => void submit()}>
              {`تأكيد تقييم ${selected} من 5`}
            </Button>
          ) : null}
          {blocked ? (
            <Button
              disabled={busy}
              variant="secondary"
              onPress={async () => {
                if (sending.current) return;
                sending.current = true;
                setBusy(true);
                try {
                  await recover();
                } finally {
                  sending.current = false;
                  setBusy(false);
                }
              }}
            >
              إعادة التحقق من التقييم
            </Button>
          ) : null}
        </>
      )}
      {message ? <Body role="status" color="muted">{message}</Body> : null}
    </Stack>
  );
}
