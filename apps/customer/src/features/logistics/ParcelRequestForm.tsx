import type {
  ActiveServiceArea,
  CustomerAddress,
  ParcelItemType,
  ParcelPolicy,
  ParcelSizeClass,
} from '@bthwani/api-client';
import type { Dispatch, SetStateAction } from 'react';
import {
  Banner,
  Body,
  Button,
  Card,
  Field,
  Row,
  SectionTitle,
  Stack,
} from '@bthwani/ui-expo/components';
import { LocationPinPicker } from '@bthwani/ui-expo/location-pin-picker';
import { ServiceAddressChoices } from '../addresses/ServiceAddressChoices';
import { TransportAreaStatus } from '../transport/TransportAreaStatus';
import type { TransportAreaRead, TransportLocation } from '../transport/transport-locations';
import { ParcelPolicyFields } from './ParcelPolicyFields';

type Props = {
  areaRead: TransportAreaRead<ActiveServiceArea>;
  areas: ActiveServiceArea[];
  savedAddresses: {
    addresses: CustomerAddress[];
    failed: boolean;
    retry: () => void;
  };
  pickup: TransportLocation;
  dropoff: TransportLocation;
  pickupPin: { lat: number; lng: number } | null;
  dropoffPin: { lat: number; lng: number } | null;
  canSubmitLocations: boolean;
  onSwapLocations: () => void;
  onReload: () => void;
  onSelectAddress: (side: 'pickup' | 'dropoff', item: CustomerAddress) => void;
  onChangeArea: (side: 'pickup' | 'dropoff', areaId: number) => void;
  onChangeLocation: (side: 'pickup' | 'dropoff', areaId: number | undefined, address: string) => void;
  onSetAccessNote: (side: 'pickup' | 'dropoff', note: string) => void;
  onSetPin: (side: 'pickup' | 'dropoff', lat: string, lng: string) => void;
  recipientName: string;
  setRecipientName: (value: string) => void;
  description: string;
  setDescription: (value: string) => void;
  parcelPolicy: ParcelPolicy | null | undefined;
  itemType: ParcelItemType | null;
  setItemType: Dispatch<SetStateAction<ParcelItemType | null>>;
  sizeClass: ParcelSizeClass | null;
  setSizeClass: Dispatch<SetStateAction<ParcelSizeClass | null>>;
  weightKg: string;
  setWeightKg: (value: string) => void;
  fragile: boolean;
  setFragile: Dispatch<SetStateAction<boolean>>;
  busy: boolean;
  loading: boolean;
  restoring: boolean;
  storageBlocked: boolean;
  hasPending: boolean;
  checkpointId: string | undefined;
  recoveryMessage: string;
  notice: string;
  error: string;
  onSubmit: () => void;
  onRestore: () => void;
};

export function ParcelRequestForm({
  areaRead,
  areas,
  savedAddresses,
  pickup,
  dropoff,
  pickupPin,
  dropoffPin,
  canSubmitLocations,
  onSwapLocations,
  onReload,
  onSelectAddress,
  onChangeArea,
  onChangeLocation,
  onSetAccessNote,
  onSetPin,
  recipientName,
  setRecipientName,
  description,
  setDescription,
  parcelPolicy,
  itemType,
  setItemType,
  sizeClass,
  setSizeClass,
  weightKg,
  setWeightKg,
  fragile,
  setFragile,
  busy,
  loading,
  restoring,
  storageBlocked,
  hasPending,
  checkpointId,
  recoveryMessage,
  notice,
  error,
  onSubmit,
  onRestore,
}: Props) {
  const locked = busy || hasPending;
  return (
    <Card elevated>
      <SectionTitle>طلب وصل لي جديد</SectionTitle>
      <Body color="muted">أرسل غرضًا من نقطة إلى أخرى بشكل مستقل عن المتاجر. لا يتم احتساب رسوم تلقائية قبل مراجعة المشغل.</Body>
      <Button
        variant="secondary"
        disabled={locked || (!pickup.address && !dropoff.address)}
        onPress={onSwapLocations}
      >
        تبديل الاستلام والتسليم
      </Button>
      <Body size="caption" color="muted">عند التبديل، أدخل اسم المستلم في موقع التسليم الجديد.</Body>
      <TransportAreaStatus read={areaRead} disabled={busy} onRetry={onReload} />
      <ServiceAddressChoices
        addresses={savedAddresses.addresses}
        areas={areas}
        label="استخدام عنوان محفوظ للاستلام"
        areaId={pickup.areaId}
        address={pickup.address}
        latitude={pickup.latitude}
        longitude={pickup.longitude}
        disabled={locked}
        onSelect={item => onSelectAddress('pickup', item)}
      />
      {areas.length > 0 ? (
        <Stack gap="xs">
          <Body emphasis="strong">منطقة الاستلام</Body>
          <Row gap="xs" flexWrap="wrap">
            {areas.map(a => (
              <Button
                key={`p-${a.serviceAreaId}`}
                compact
                selected={pickup.areaId === a.serviceAreaId}
                variant={pickup.areaId === a.serviceAreaId ? 'tonal' : 'secondary'}
                disabled={locked}
                onPress={() => { if (pickup.areaId !== a.serviceAreaId) onChangeArea('pickup', a.serviceAreaId); }}
              >
                {`${a.cityName} — ${a.serviceAreaName}`}
              </Button>
            ))}
          </Row>
        </Stack>
      ) : null}
      <Field label="عنوان الاستلام" value={pickup.address} onChangeText={address => onChangeLocation('pickup', pickup.areaId, address)} maxLength={240} disabled={locked} />
      <Field label="تفاصيل الوصول للاستلام (اختياري)" value={pickup.accessNote} onChangeText={note => onSetAccessNote('pickup', note)} maxLength={160} disabled={locked} />
      <LocationPinPicker
        locationKey={JSON.stringify([pickup.areaId, pickup.address])}
        label="اختيار نقطة الاستلام من الخريطة"
        latitudeLabel="خط عرض الاستلام"
        longitudeLabel="خط طول الاستلام"
        disabled={locked}
        latitude={pickup.latitude}
        longitude={pickup.longitude}
        onSelect={(lat, lng) => onSetPin('pickup', lat, lng)}
      />
      <ServiceAddressChoices
        addresses={savedAddresses.addresses}
        areas={areas}
        label="استخدام عنوان محفوظ للتسليم"
        areaId={dropoff.areaId}
        address={dropoff.address}
        recipient={recipientName}
        latitude={dropoff.latitude}
        longitude={dropoff.longitude}
        disabled={locked}
        onSelect={item => onSelectAddress('dropoff', item)}
      />
      {areas.length > 0 ? (
        <Stack gap="xs">
          <Body emphasis="strong">منطقة التسليم</Body>
          <Row gap="xs" flexWrap="wrap">
            {areas.map(a => (
              <Button
                key={`d-${a.serviceAreaId}`}
                compact
                selected={dropoff.areaId === a.serviceAreaId}
                variant={dropoff.areaId === a.serviceAreaId ? 'tonal' : 'secondary'}
                disabled={locked}
                onPress={() => { if (dropoff.areaId !== a.serviceAreaId) onChangeArea('dropoff', a.serviceAreaId); }}
              >
                {`${a.cityName} — ${a.serviceAreaName}`}
              </Button>
            ))}
          </Row>
        </Stack>
      ) : null}
      <Field label="عنوان التسليم" value={dropoff.address} onChangeText={address => onChangeLocation('dropoff', dropoff.areaId, address)} maxLength={240} disabled={locked} />
      <Field label="تفاصيل الوصول للتسليم (اختياري)" value={dropoff.accessNote} onChangeText={note => onSetAccessNote('dropoff', note)} maxLength={160} disabled={locked} />
      <LocationPinPicker
        locationKey={JSON.stringify([dropoff.areaId, dropoff.address])}
        label="اختيار نقطة التسليم من الخريطة"
        latitudeLabel="خط عرض التسليم"
        longitudeLabel="خط طول التسليم"
        disabled={locked}
        latitude={dropoff.latitude}
        longitude={dropoff.longitude}
        onSelect={(lat, lng) => onSetPin('dropoff', lat, lng)}
      />
      <Body size="caption" color="muted">اختر نقطة لكل عنوان أو أدخل إحداثياتها يدويًا. يلزم تحديد النقطتين للإرسال، ولا تحتاج إلى صلاحية موقع الجهاز.</Body>
      <Field label="اسم المستلم" value={recipientName} onChangeText={setRecipientName} maxLength={100} disabled={locked} />
      <Field label="وصف الغرض" value={description} onChangeText={setDescription} maxLength={200} disabled={locked} />
      <ParcelPolicyFields
        parcelPolicy={parcelPolicy}
        itemType={itemType}
        setItemType={setItemType}
        sizeClass={sizeClass}
        setSizeClass={setSizeClass}
        weightKg={weightKg}
        setWeightKg={setWeightKg}
        fragile={fragile}
        setFragile={setFragile}
        disabled={locked}
        loading={loading}
        busy={busy}
        onReloadPolicy={onReload}
      />
      {savedAddresses.failed ? (
        <Button compact variant="ghost" disabled={busy} onPress={savedAddresses.retry}>
          إعادة تحميل العناوين المحفوظة
        </Button>
      ) : null}
      <Button
        variant="primary"
        disabled={busy || restoring || storageBlocked || (!hasPending && (!canSubmitLocations || !pickupPin || !dropoffPin || parcelPolicy === undefined))}
        onPress={onSubmit}
      >
        {checkpointId ? 'إعادة محاولة الطلب نفسه' : 'إرسال طلب وصل لي'}
      </Button>
      {checkpointId || storageBlocked ? (
        <Button variant="ghost" disabled={busy || restoring} onPress={onRestore}>
          تحقّق من حالة الطلب المحفوظ
        </Button>
      ) : null}
      {recoveryMessage ? <Banner tone="warning" role="alert">{recoveryMessage}</Banner> : null}
      {notice ? <Banner tone="success">{notice}</Banner> : null}
      {error ? <Banner tone="warning" role="alert">{error}</Banner> : null}
    </Card>
  );
}
