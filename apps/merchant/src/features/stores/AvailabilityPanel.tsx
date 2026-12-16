import { useState } from 'react';
import { Body, Button, Field, Row, SectionTitle, Stack } from '@bthwani/ui-expo/components';
import type { SetStoreAvailabilityInput, StoreAvailability } from '@bthwani/api-client';

type Props = {
 availability: StoreAvailability;
 busy: boolean;
 onSave: (input: SetStoreAvailabilityInput) => void;
};

export function AvailabilityPanel({ availability, busy, onSave }: Props) {
 const [reason, setReason] = useState(availability.pauseReason);
 const [pickupEnabled, setPickupEnabled] = useState(availability.pickupEnabled);
 const [deliveryEnabled, setDeliveryEnabled] = useState(availability.deliveryEnabled);
 const [methodWarning, setMethodWarning] = useState('');

 const methodsChanged =
  pickupEnabled !== availability.pickupEnabled ||
  deliveryEnabled !== availability.deliveryEnabled;

 function togglePickup() {
  const next = !pickupEnabled;
  if (!next && !deliveryEnabled) {
   setMethodWarning('يجب تفعيل طريقة خدمة واحدة على الأقل.');
   return;
  }
  setMethodWarning('');
  setPickupEnabled(next);
 }

 function toggleDelivery() {
  const next = !deliveryEnabled;
  if (!pickupEnabled && !next) {
   setMethodWarning('يجب تفعيل طريقة خدمة واحدة على الأقل.');
   return;
  }
  setMethodWarning('');
  setDeliveryEnabled(next);
 }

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
        pickupEnabled,
        deliveryEnabled,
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
        pickupEnabled,
        deliveryEnabled,
        revision: availability.revision,
       })
      }
     >
      فتح استقبال الطلبات
     </Button>
    </>
   )}
   <Stack gap="sm" borderTopWidth={1} borderColor="border" padding="sm">
    <Body align="right" emphasis="strong">
     طرق الخدمة المتاحة
    </Body>
    <Row gap="sm" flexWrap="wrap">
     <Button
      flex={1}
      compact
      selected={pickupEnabled}
      variant={pickupEnabled ? 'tonal' : 'secondary'}
      disabled={busy}
      onPress={togglePickup}
     >
      الاستلام من المتجر
     </Button>
     <Button
      flex={1}
      compact
      selected={deliveryEnabled}
      variant={deliveryEnabled ? 'tonal' : 'secondary'}
      disabled={busy}
      onPress={toggleDelivery}
     >
      التوصيل
     </Button>
    </Row>
    {methodWarning ? (
     <Body align="right" role="alert" color="warning">
      {methodWarning}
     </Body>
    ) : null}
    <Button
     variant="secondary"
     disabled={busy || !methodsChanged}
     onPress={() =>
      onSave({
       acceptingOrders: availability.acceptingOrders,
       pauseReason: availability.acceptingOrders ? '' : availability.pauseReason,
       pickupEnabled,
       deliveryEnabled,
       revision: availability.revision,
      })
     }
    >
     حفظ طرق الخدمة
    </Button>
   </Stack>
  </Stack>
 );
}
