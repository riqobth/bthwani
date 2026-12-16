import { useState } from 'react';
import { Body, Button, Field, SectionTitle, Stack } from '@bthwani/ui-expo/components';
import type { SetStoreAvailabilityInput, StoreAvailability } from '@bthwani/api-client';

type Props = {
 availability: StoreAvailability;
 busy: boolean;
 onSave: (input: SetStoreAvailabilityInput) => void;
};

export function AvailabilityPanel({ availability, busy, onSave }: Props) {
 const [reason, setReason] = useState(availability.pauseReason);

 return (
  <Stack gap="md" padding="lg" radius="card" background="surface" borderWidth={1} borderColor="border">
   <SectionTitle align="right">حالة استقبال الطلبات</SectionTitle>
   {availability.acceptingOrders ? (
    <>
     <Body align="right" color="success" emphasis="strong">
      المتجر يستقبل الطلبات حاليًا
     </Body>
     <Field
      align="right"
      aria-label="سبب الإيقاف المؤقت (اختياري)"
      placeholder="سبب الإيقاف المؤقت (اختياري)"
      maxLength={200}
      value={reason}
      disabled={busy}
      onChangeText={setReason}
     />
     <Button
      variant="danger"
      disabled={busy}
      onPress={() =>
       onSave({
        acceptingOrders: false,
        pauseReason: reason.trim(),
        revision: availability.revision,
       })
      }
     >
      إيقاف استقبال الطلبات مؤقتًا
     </Button>
    </>
   ) : (
    <>
     <Body align="right" color="warning" emphasis="strong">
      استقبال الطلبات متوقف مؤقتًا
     </Body>
     {availability.pauseReason ? (
      <Body align="right" color="muted">
       السبب الحالي: {availability.pauseReason}
      </Body>
     ) : null}
     <Button
      variant="primary"
      disabled={busy}
      onPress={() =>
       onSave({
        acceptingOrders: true,
        pauseReason: '',
        revision: availability.revision,
       })
      }
     >
      فتح استقبال الطلبات
     </Button>
    </>
   )}
  </Stack>
 );
}
