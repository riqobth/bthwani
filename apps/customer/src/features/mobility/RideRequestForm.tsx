import { useState } from 'react';
import { ScrollView, View } from 'react-native';
import type {
  ActiveServiceArea,
  CustomerAddress,
  RideFareEstimate,
  RideVehicleClass,
} from '@bthwani/api-client';
import {
  Banner,
  Body,
  Button,
  Card,
  Field,
  Row,
  Stack,
} from '@bthwani/ui/components';
import { RideFareEstimateBreakdown } from './RideFareEstimateBreakdown';
import { ServiceAddressChoices } from '../addresses/ServiceAddressChoices';
import { TransportAreaStatus } from '../transport/TransportAreaStatus';
import type { TransportAreaRead, TransportLocation } from '../transport/transport-locations';
import { RideRouteMap } from './RideRouteMap';

type Props = {
  vehicleClass: RideVehicleClass;
  setVehicleClass: (value: RideVehicleClass) => void;
  areaRead: TransportAreaRead<ActiveServiceArea>;
  areas: ActiveServiceArea[];
  savedAddresses: {
    addresses: CustomerAddress[];
    failed: boolean;
    retry: () => void;
  };
  pickup: TransportLocation;
  dropoff: TransportLocation;
  intermediate: TransportLocation;
  intermediateEnabled: boolean;
  onToggleIntermediate: () => void;
  onChangeIntermediateArea: (areaId: number) => void;
  onChangeIntermediateLocation: (address: string) => void;
  onSetIntermediateAccessNote: (note: string) => void;
  onSetIntermediatePin: (lat: string, lng: string) => void;
  onSelectIntermediateAddress: (item: CustomerAddress) => void;
  canSubmitLocations: boolean;
  onReload: () => void;
  onSelectAddress: (side: 'pickup' | 'dropoff', item: CustomerAddress) => void;
  onChangeArea: (side: 'pickup' | 'dropoff', areaId: number) => void;
  onChangeLocation: (side: 'pickup' | 'dropoff', areaId: number | undefined, address: string) => void;
  onSetAccessNote: (side: 'pickup' | 'dropoff', note: string) => void;
  onSetPin: (side: 'pickup' | 'dropoff', lat: string, lng: string) => void;
  busy: boolean;
  loading: boolean;
  restoring: boolean;
  storageBlocked: boolean;
  hasPending: boolean;
  hasRows: boolean;
  checkpointId: string | undefined;
  recoveryMessage: string;
  notice: string;
  error: string;
  onSubmit: () => void;
  onRestore: () => void;
  canEstimate: boolean;
  fareEstimate: RideFareEstimate | null;
  fareEstimateBusy: boolean;
  fareEstimateError: string;
  onEstimateFare: () => void;
  onOpenHistory: () => void;
};

export function RideRequestForm({
  vehicleClass,
  setVehicleClass,
  areaRead,
  areas,
  savedAddresses,
  pickup,
  dropoff,
  intermediate,
  intermediateEnabled,
  onToggleIntermediate,
  onChangeIntermediateArea,
  onChangeIntermediateLocation,
  onSetIntermediateAccessNote,
  onSetIntermediatePin,
  onSelectIntermediateAddress,
  canSubmitLocations,
  onReload,
  onSelectAddress,
  onChangeArea,
  onChangeLocation,
  onSetAccessNote,
  onSetPin,
  busy,
  loading,
  restoring,
  storageBlocked,
  hasPending,
  hasRows,
  checkpointId,
  recoveryMessage,
  notice,
  error,
  onSubmit,
  onRestore,
  canEstimate,
  fareEstimate,
  fareEstimateBusy,
  fareEstimateError,
  onEstimateFare,
  onOpenHistory,
}: Props) {
  const locked = busy || hasPending;
  const [detailsExpanded, setDetailsExpanded] = useState(false);
  return (
    <View style={{ flex: 1, position: 'relative' }}>
      {recoveryMessage ? <Banner tone="warning" role="status">{recoveryMessage}</Banner> : null}
      {checkpointId || storageBlocked ? (
        <Button variant="secondary" disabled={busy || restoring} onPress={onRestore}>
          تحقّق من حالة طلب الرحلة المحفوظ
        </Button>
      ) : null}
      {notice ? <Banner tone="success">{notice}</Banner> : null}
      {error ? <Banner tone="warning" role="alert">{error}</Banner> : null}
      <RideRouteMap
        pickup={pickup}
        intermediate={intermediate}
        dropoff={dropoff}
        intermediateEnabled={intermediateEnabled}
        disabled={locked}
        vehicleClass={vehicleClass}
        setVehicleClass={setVehicleClass}
        onChangeLocation={onChangeLocation}
        onSetPickupPin={(latitude, longitude) => onSetPin('pickup', latitude, longitude)}
        onSetIntermediatePin={onSetIntermediatePin}
        onSetDropoffPin={(latitude, longitude) => onSetPin('dropoff', latitude, longitude)}
        requestDisabled={busy || restoring || storageBlocked || !canSubmitLocations}
        requestLabel={hasPending ? 'إعادة المحاولة' : 'طلب الرحلة'}
        onRequest={onSubmit}
        onOpenDetails={() => setDetailsExpanded(value => !value)}
        onOpenHistory={onOpenHistory}
      />
    {detailsExpanded ? <View style={{ position: 'absolute', top: 8, start: 8, end: 8, bottom: 108, zIndex: 3 }}>
    <ScrollView keyboardShouldPersistTaps="handled" style={{ flex: 1 }} contentContainerStyle={{ paddingBottom: 12 }}>
    <Card elevated>
      <Button compact variant="ghost" onPress={() => setDetailsExpanded(false)}>إغلاق تفاصيل الرحلة</Button>
      <TransportAreaStatus read={areaRead} disabled={busy} onRetry={onReload} />
      <ServiceAddressChoices
        addresses={savedAddresses.addresses}
        areas={areas}
        label="استخدام عنوان محفوظ للانطلاق"
        areaId={pickup.areaId}
        address={pickup.address}
        latitude={pickup.latitude}
        longitude={pickup.longitude}
        disabled={locked}
        onSelect={item => onSelectAddress('pickup', item)}
      />
      {areas.length > 0 ? (
        <Stack gap="xs">
          <Body emphasis="strong">منطقة الانطلاق</Body>
          <Row gap="xs" flexWrap="wrap">
            {areas.map(a => (
              <Button
                key={`rp-${a.serviceAreaId}`}
                compact
                flex={1}
                selected={pickup.areaId === a.serviceAreaId}
                variant={pickup.areaId === a.serviceAreaId ? 'tonal' : 'secondary'}
                disabled={locked}
                onPress={() => { if (pickup.areaId !== a.serviceAreaId) onChangeArea('pickup', a.serviceAreaId); }}
              >
                {`${a.cityName}\n${a.serviceAreaName}`}
              </Button>
            ))}
          </Row>
        </Stack>
      ) : null}
      <Field label="تفاصيل الوصول للانطلاق (اختياري)" value={pickup.accessNote} onChangeText={note => onSetAccessNote('pickup', note)} maxLength={160} disabled={locked} />
      <RideCoordinateFields label="الانطلاق" required={intermediateEnabled} disabled={locked}
        latitude={pickup.latitude} longitude={pickup.longitude}
        onChange={(latitude, longitude) => onSetPin('pickup', latitude, longitude)} />
      <Button variant="secondary" compact disabled={locked} onPress={onToggleIntermediate}>
        {intermediateEnabled ? 'إزالة الوقفة الوسيطة' : 'إضافة وقفة وسيطة واحدة (اختياري)'}
      </Button>
      {intermediateEnabled ? (
        <Stack gap="xs">
          <Body emphasis="strong">الوقفة الوسيطة</Body>
          <ServiceAddressChoices
            addresses={savedAddresses.addresses}
            areas={areas}
            label="استخدام عنوان محفوظ للوقفة"
            areaId={intermediate.areaId}
            address={intermediate.address}
            latitude={intermediate.latitude}
            longitude={intermediate.longitude}
            disabled={locked}
            onSelect={onSelectIntermediateAddress}
          />
          <Row gap="xs" flexWrap="wrap">
            {areas.map(area => (
              <Button key={`rs-${area.serviceAreaId}`} compact flex={1} selected={intermediate.areaId === area.serviceAreaId}
                variant={intermediate.areaId === area.serviceAreaId ? 'tonal' : 'secondary'} disabled={locked}
                onPress={() => { if (intermediate.areaId !== area.serviceAreaId) onChangeIntermediateArea(area.serviceAreaId); }}>
                {`${area.cityName}\n${area.serviceAreaName}`}
              </Button>
            ))}
          </Row>
          <Field label="عنوان الوقفة الوسيطة" value={intermediate.address} onChangeText={onChangeIntermediateLocation} maxLength={240} disabled={locked} />
          <Field label="تفاصيل الوصول للوقفة (اختياري)" value={intermediate.accessNote} onChangeText={onSetIntermediateAccessNote} maxLength={160} disabled={locked} />
          <Body size="caption" color="muted">حدّد إحداثيات النقاط الثلاث واعرض تقدير أجرة المسار قبل طلب رحلة بوقفة.</Body>
          <RideCoordinateFields label="الوقفة الوسيطة" required disabled={locked}
            latitude={intermediate.latitude} longitude={intermediate.longitude} onChange={onSetIntermediatePin} />
        </Stack>
      ) : null}
      <ServiceAddressChoices
        addresses={savedAddresses.addresses}
        areas={areas}
        label="استخدام عنوان محفوظ للوصول"
        areaId={dropoff.areaId}
        address={dropoff.address}
        latitude={dropoff.latitude}
        longitude={dropoff.longitude}
        disabled={locked}
        onSelect={item => onSelectAddress('dropoff', item)}
      />
      {areas.length > 0 ? (
        <Stack gap="xs">
          <Body emphasis="strong">منطقة الوصول</Body>
          <Row gap="xs" flexWrap="wrap">
            {areas.map(a => (
              <Button
                key={`rd-${a.serviceAreaId}`}
                compact
                flex={1}
                selected={dropoff.areaId === a.serviceAreaId}
                variant={dropoff.areaId === a.serviceAreaId ? 'tonal' : 'secondary'}
                disabled={locked}
                onPress={() => { if (dropoff.areaId !== a.serviceAreaId) onChangeArea('dropoff', a.serviceAreaId); }}
              >
                {`${a.cityName}\n${a.serviceAreaName}`}
              </Button>
            ))}
          </Row>
        </Stack>
      ) : null}
      <Field label="تفاصيل الوصول للوجهة (اختياري)" value={dropoff.accessNote} onChangeText={note => onSetAccessNote('dropoff', note)} maxLength={160} disabled={locked} />
      <RideCoordinateFields label="الوصول" required={intermediateEnabled} disabled={locked}
        latitude={dropoff.latitude} longitude={dropoff.longitude}
        onChange={(latitude, longitude) => onSetPin('dropoff', latitude, longitude)} />
      <Body size="caption" color="muted">يمكنك إدخال الإحداثيات يدويًا دون الحاجة لصلاحية موقع الجهاز.</Body>
      {canEstimate ? (
        <Button
          variant="secondary"
          disabled={locked || fareEstimateBusy}
          onPress={onEstimateFare}
        >
          {fareEstimateBusy ? 'جارٍ حساب التقدير…' : 'عرض تقدير الأجرة'}
        </Button>
      ) : null}
      {fareEstimateError ? (
        <Banner tone="warning" role="alert">{fareEstimateError}</Banner>
      ) : null}
      {fareEstimate ? (
        <RideFareEstimateBreakdown estimate={fareEstimate}/>
      ) : null}
      {savedAddresses.failed ? (
        <Button compact variant="ghost" disabled={busy} onPress={savedAddresses.retry}>
          إعادة تحميل العناوين المحفوظة
        </Button>
      ) : null}
      <Button variant="primary" disabled={busy || restoring || storageBlocked || !canSubmitLocations} onPress={onSubmit}>
        {hasPending ? 'إعادة محاولة الطلب نفسه' : 'طلب الرحلة'}
      </Button>
      {!loading && !hasRows ? (
        <Button variant="secondary" onPress={onReload}>إعادة تحميل بيانات الرحلات</Button>
      ) : null}
      </Card>
    </ScrollView>
    </View> : null}
    </View>
  );
}

function RideCoordinateFields({
  label,
  required = false,
  disabled,
  latitude,
  longitude,
  onChange,
}: {
  label: string;
  required?: boolean;
  disabled: boolean;
  latitude: string;
  longitude: string;
  onChange: (latitude: string, longitude: string) => void;
}) {
  const [expanded, setExpanded] = useState(false);
  return (
    <Stack gap="xs">
      <Button compact variant="ghost" disabled={disabled} onPress={() => setExpanded(value => !value)}>
        {expanded ? `إخفاء إحداثيات ${label}` : `إدخال إحداثيات ${label} يدويًا${required ? ' (مطلوبة)' : ''}`}
      </Button>
      {expanded ? (
        <Row gap="sm" flexWrap="wrap">
          <Field label={`خط عرض ${label}`} value={latitude} onChangeText={value => onChange(value, longitude)} keyboardType="decimal-pad" maxLength={12} disabled={disabled} />
          <Field label={`خط طول ${label}`} value={longitude} onChangeText={value => onChange(latitude, value)} keyboardType="decimal-pad" maxLength={12} disabled={disabled} />
        </Row>
      ) : null}
    </Stack>
  );
}
