import {
  formatMoney,
  type ActiveServiceArea,
  type CustomerAddress,
  type RideFareEstimate,
  type RideVehicleClass,
} from '@bthwani/api-client';
import {
  Banner,
  Body,
  Button,
  Card,
  Field,
  Row,
  SectionTitle,
  Stack,
} from '@bthwani/ui/components';
import { LocationPinPicker } from '@bthwani/ui/location-pin-picker';
import { ServiceAddressChoices } from '../addresses/ServiceAddressChoices';
import { TransportAreaStatus } from '../transport/TransportAreaStatus';
import type { TransportAreaRead, TransportLocation } from '../transport/transport-locations';

const classLabels: Record<RideVehicleClass, string> = {
  economy: 'اقتصادية',
  comfort: 'مريحة',
  motorcycle: 'دراجة نارية',
};
const classOptions: RideVehicleClass[] = ['economy', 'comfort', 'motorcycle'];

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
};

export function RideRequestForm({
  vehicleClass,
  setVehicleClass,
  areaRead,
  areas,
  savedAddresses,
  pickup,
  dropoff,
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
}: Props) {
  const locked = busy || hasPending;
  return (
    <Card elevated>
      <SectionTitle>طلب رحلة ركاب</SectionTitle>
      <Body color="muted">اختر الفئة ونقطتي الانطلاق والوصول. ستراجع الأجرة التي يحددها فريق التشغيل قبل عرض الرحلة على الكباتن.</Body>
      <Row gap="xs" flexWrap="wrap">
        {classOptions.map(option => (
          <Button
            key={option}
            compact
            selected={vehicleClass === option}
            variant={vehicleClass === option ? 'tonal' : 'secondary'}
            disabled={locked}
            onPress={() => setVehicleClass(option)}
          >
            {classLabels[option]}
          </Button>
        ))}
      </Row>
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
      <Field label="عنوان الانطلاق" value={pickup.address} onChangeText={address => onChangeLocation('pickup', pickup.areaId, address)} maxLength={240} disabled={locked} />
      <Field label="تفاصيل الوصول للانطلاق (اختياري)" value={pickup.accessNote} onChangeText={note => onSetAccessNote('pickup', note)} maxLength={160} disabled={locked} />
      <LocationPinPicker
        locationKey={JSON.stringify([pickup.areaId, pickup.address])}
        label="اختيار نقطة الانطلاق من الخريطة"
        latitudeLabel="خط عرض الانطلاق (اختياري)"
        longitudeLabel="خط طول الانطلاق (اختياري)"
        disabled={locked}
        latitude={pickup.latitude}
        longitude={pickup.longitude}
        onSelect={(lat, lng) => onSetPin('pickup', lat, lng)}
      />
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
      <Field label="عنوان الوصول" value={dropoff.address} onChangeText={address => onChangeLocation('dropoff', dropoff.areaId, address)} maxLength={240} disabled={locked} />
      <Field label="تفاصيل الوصول للوجهة (اختياري)" value={dropoff.accessNote} onChangeText={note => onSetAccessNote('dropoff', note)} maxLength={160} disabled={locked} />
      <LocationPinPicker
        locationKey={JSON.stringify([dropoff.areaId, dropoff.address])}
        label="اختيار نقطة الوصول من الخريطة"
        latitudeLabel="خط عرض الوصول (اختياري)"
        longitudeLabel="خط طول الوصول (اختياري)"
        disabled={locked}
        latitude={dropoff.latitude}
        longitude={dropoff.longitude}
        onSelect={(lat, lng) => onSetPin('dropoff', lat, lng)}
      />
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
        <Stack gap="xs" padding="md" borderWidth={1} borderColor="border" radius="control">
          <Row alignItems="center" justifyContent="space-between" gap="sm" flexWrap="wrap">
            <Body emphasis="strong">الأجرة التقديرية</Body>
            <Body emphasis="strong" color="accent">
              {formatMoney(fareEstimate.estimatedTotalMinor, fareEstimate.currency)}
            </Body>
          </Row>
          <Body size="caption" color="muted">{fareEstimate.basisSummary}</Body>
          <Body size="caption" color="muted">
            {`أجرة بداية: ${formatMoney(fareEstimate.baseFareMinor, fareEstimate.currency)} · المسافة: ${fareEstimate.distanceKm.toFixed(2)} كم × ${formatMoney(fareEstimate.perKmRateMinor, fareEstimate.currency)} = ${formatMoney(fareEstimate.distanceFareMinor, fareEstimate.currency)}`}
          </Body>
          {fareEstimate.minimumApplied ? (
            <Body size="caption" color="muted">
              {`طُبّق الحد الأدنى للأجرة: ${formatMoney(fareEstimate.minimumFareMinor, fareEstimate.currency)}`}
            </Body>
          ) : null}
          <Body size="caption" color="warning">
            {`${fareEstimate.disclaimer || 'هذه أجرة تقديرية فقط، وتُعتمد الأجرة النهائية بعد مراجعة فريق التشغيل.'}`}
          </Body>
        </Stack>
      ) : null}
      {savedAddresses.failed ? (
        <Button compact variant="ghost" disabled={busy} onPress={savedAddresses.retry}>
          إعادة تحميل العناوين المحفوظة
        </Button>
      ) : null}
      <Button variant="primary" disabled={busy || restoring || storageBlocked || !canSubmitLocations} onPress={onSubmit}>
        {hasPending ? 'إعادة محاولة الطلب نفسه' : 'طلب الرحلة'}
      </Button>
      {recoveryMessage ? <Banner tone="warning" role="status">{recoveryMessage}</Banner> : null}
      {checkpointId || storageBlocked ? (
        <Button variant="secondary" disabled={busy || restoring} onPress={onRestore}>
          تحقّق من حالة طلب الرحلة المحفوظ
        </Button>
      ) : null}
      {notice ? <Banner tone="success">{notice}</Banner> : null}
      {error ? <Banner tone="warning" role="alert">{error}</Banner> : null}
      {!loading && !hasRows ? (
        <Button variant="secondary" onPress={onReload}>إعادة تحميل بيانات الرحلات</Button>
      ) : null}
    </Card>
  );
}
