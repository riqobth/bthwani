import { useState } from 'react';
import type { ActiveServiceArea, CustomerAddress } from '@bthwani/api-client';
import { Banner, Body, Button, Card, Field, Row, SectionTitle, Stack } from '@bthwani/ui/components';
import { LocationPinPicker } from '@bthwani/ui/location-pin-picker';
import { localSimulation } from '@bthwani/ui/local-simulation';
import { ParcelItemSuggestions } from './ParcelItemSuggestions';
import { ServiceAddressChoices } from '../addresses/ServiceAddressChoices';
import { TransportAreaStatus } from '../transport/TransportAreaStatus';
import type { TransportAreaRead, TransportLocation } from '../transport/transport-locations';

type Props = {
  areaRead: TransportAreaRead<ActiveServiceArea>;
  areas: ActiveServiceArea[];
  savedAddresses: { addresses: CustomerAddress[]; failed: boolean; retry: () => void };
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
  areaRead, areas, savedAddresses, pickup, dropoff, pickupPin, dropoffPin,
  canSubmitLocations, onSwapLocations, onReload, onSelectAddress, onChangeArea,
  onChangeLocation, onSetAccessNote, onSetPin, recipientName, setRecipientName,
  description, setDescription, busy, loading, restoring, storageBlocked,
  hasPending, checkpointId, recoveryMessage, notice, error, onSubmit, onRestore,
}: Props) {
  const [showAccessNotes, setShowAccessNotes] = useState(false);
  const locked = busy || hasPending;
  const renderStop = (side: 'pickup' | 'dropoff', location: TransportLocation, pin: { lat: number; lng: number } | null) => {
    const pickupStop = side === 'pickup';
    const label = pickupStop ? 'الاستلام' : 'التسليم';
    return (
      <Stack gap="sm" padding="md" testID={pickupStop ? 'parcel-pickup-section' : 'parcel-dropoff-section'}>
        <Row alignItems="center" justifyContent="space-between">
          <SectionTitle>{label}</SectionTitle>
          <Body role="status" size="caption" color={pin ? 'success' : 'warning'}>
            {pin ? 'الموقع محدد' : 'حدد الموقع'}
          </Body>
        </Row>
        <ServiceAddressChoices
          addresses={savedAddresses.addresses}
          areas={areas}
          label={pickupStop ? 'عنوان محفوظ للاستلام' : 'عنوان محفوظ للتسليم'}
          areaId={location.areaId}
          address={location.address}
          recipient={pickupStop ? undefined : recipientName}
          latitude={location.latitude}
          longitude={location.longitude}
          disabled={locked}
          onSelect={item => onSelectAddress(side, item)}
        />
        {areas.length > 1 ? <Stack gap="xs">
          <Body size="caption" color="muted">منطقة الخدمة</Body>
          <Row gap="xs" flexWrap="wrap">
            {areas.map(area => <Button key={`${side}-${area.serviceAreaId}`} compact
              selected={location.areaId === area.serviceAreaId}
              variant={location.areaId === area.serviceAreaId ? 'tonal' : 'secondary'}
              disabled={locked} onPress={() => onChangeArea(side, area.serviceAreaId)}>
              {`${area.cityName} — ${area.serviceAreaName}`}
            </Button>)}
          </Row>
        </Stack> : null}
        <Field label={pickupStop ? 'عنوان الاستلام' : 'عنوان التسليم'} value={location.address}
          onChangeText={address => onChangeLocation(side, location.areaId, address)} maxLength={240} disabled={locked} />
        {showAccessNotes ? <Field label={pickupStop ? 'تفاصيل وصول الاستلام (اختياري)' : 'تفاصيل وصول التسليم (اختياري)'} value={location.accessNote}
          onChangeText={note => onSetAccessNote(side, note)} maxLength={160} disabled={locked} /> : null}
        <LocationPinPicker locationKey={JSON.stringify([location.areaId, location.address])}
          label={`تحديد موقع ${pickupStop ? 'الاستلام' : 'التسليم'}`}
          latitudeLabel="خط العرض" longitudeLabel="خط الطول" disabled={locked}
          latitude={location.latitude} longitude={location.longitude}
          onSelect={(lat, lng) => onSetPin(side, lat, lng)} />
      </Stack>
    );
  };

  return (
    <Stack gap="md" padding="xs" testID="customer-parcel-request-form">
      <Card elevated padding="md" gap="xs" testID="parcel-request-overview">
        <Stack gap="xs" background="brand" radius="panel" padding="sm">
          <Body color="onBrandMuted">حدد المكانين واكتب وصفًا مختصرًا. يصلك السعر للموافقة قبل التنفيذ.</Body>
        </Stack>
        <TransportAreaStatus read={areaRead} disabled={busy} onRetry={onReload} />
      </Card>

      {localSimulation ? <Card padding="md">
        <ParcelItemSuggestions description={description} onChange={setDescription} disabled={locked} />
      </Card> : null}

      <Card elevated gap="xs" testID="parcel-route-section">
        {renderStop('pickup', pickup, pickupPin)}
        <Row padding="sm" justifyContent="center">
          <Button compact variant="secondary" disabled={locked || (!pickup.address && !dropoff.address)} onPress={onSwapLocations}>
            تبديل المكانين
          </Button>
        </Row>
        <Button compact variant="ghost" expanded={showAccessNotes} disabled={locked}
          onPress={() => setShowAccessNotes(value => !value)}>
          {showAccessNotes ? 'إخفاء تفاصيل الوصول الاختيارية' : 'إضافة تفاصيل وصول اختيارية'}
        </Button>
        <Body size="caption" color="muted">بعد التبديل، أدخل اسم المستلم للمكان الجديد.</Body>
        {renderStop('dropoff', dropoff, dropoffPin)}
      </Card>

      <Card elevated padding="lg" gap="md" testID="parcel-details-section">
        <SectionTitle>بيانات الطلب</SectionTitle>
        <Field label="اسم المستلم · مطلوب" value={recipientName} onChangeText={setRecipientName} maxLength={100} disabled={locked} />
        <Field label="ماذا تريد إرساله؟ · مطلوب" value={description} onChangeText={setDescription} maxLength={200} disabled={locked} />
        <Body size="caption" color="muted">يراجع فريق الطلبات التفاصيل ويرسل السعر قبل التنفيذ.</Body>
        {savedAddresses.failed ? <Button compact variant="ghost" disabled={busy} onPress={savedAddresses.retry}>إعادة تحميل العناوين</Button> : null}
        <Button variant="primary" disabled={busy || restoring || storageBlocked || (!hasPending &&
          (!canSubmitLocations || !pickupPin || !dropoffPin || !recipientName.trim() || !description.trim()))}
          onPress={onSubmit}>
          {checkpointId ? 'إعادة المحاولة' : 'إرسال الطلب'}
        </Button>
        {checkpointId || storageBlocked ? <Button variant="ghost" disabled={busy || restoring} onPress={onRestore}>تحقق من حالة الطلب</Button> : null}
        {recoveryMessage ? <Banner tone="warning" role="alert">{recoveryMessage}</Banner> : null}
        {notice ? <Banner tone="success">{notice}</Banner> : null}
        {error ? <Banner tone="warning" role="alert">{error}</Banner> : null}
        {loading ? <Body size="caption" color="muted">جارٍ تحديث مناطق الخدمة…</Body> : null}
      </Card>
    </Stack>
  );
}
