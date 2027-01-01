import { formatParcelWeight, parseParcelWeightInput } from '@bthwani/api-client';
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
} from '@bthwani/ui/components';
import { LocationPinPicker } from '@bthwani/ui/location-pin-picker';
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

const itemTypeLabels: Record<ParcelItemType, string> = {
  documents: 'مستندات', food: 'أطعمة', electronics: 'إلكترونيات', clothing: 'ملابس', other: 'أخرى',
};
const sizeClassLabels: Record<ParcelSizeClass, string> = {
  small: 'صغير', medium: 'متوسط', large: 'كبير', oversized: 'كبير جدًا',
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
  const parsedWeight = parseParcelWeightInput(weightKg);
  const accessNotes = [
    pickup.accessNote ? `الاستلام: ${pickup.accessNote}` : null,
    dropoff.accessNote ? `التسليم: ${dropoff.accessNote}` : null,
  ].filter((note): note is string => note !== null);
  const policyDetailsReady = !parcelPolicy || (!!itemType && parcelPolicy.allowedItemTypes.includes(itemType) &&
    !!sizeClass && parcelPolicy.allowedSizeClasses.includes(sizeClass) && parsedWeight !== null &&
    parsedWeight !== 'invalid' && parsedWeight <= parcelPolicy.maxWeightGrams && (!fragile || parcelPolicy.allowFragile));
  return (
    <Stack gap="lg" padding="xs" testID="customer-parcel-request-form">
      <Card elevated padding="md" gap="sm" testID="parcel-request-overview">
        <Stack gap="xs" background="brand" radius="panel" padding="md">
          <Body color="onBrand" emphasis="strong">وصل لي · إرسال مباشر</Body>
          <SectionTitle color="onBrand">طلب توصيل جديد</SectionTitle>
          <Body color="onBrandMuted">حدد عنواني الاستلام والتسليم ونقطتيهما.</Body>
        </Stack>
        <Stack gap="sm" padding="md">
          <TransportAreaStatus read={areaRead} disabled={busy} onRetry={onReload} />
        </Stack>
      </Card>

      <Card elevated testID="parcel-pickup-section">
        <Stack gap="md" background="surface" borderWidth={1} borderColor="border" radius="card" padding="lg">
          <Stack gap="xs">
            <SectionTitle>١ · الاستلام</SectionTitle>
            <Body role="status" size="caption" color={pickupPin ? 'success' : 'warning'}>
              {pickupPin ? 'نقطة الاستلام محددة' : 'أكمل العنوان وحدد نقطة الاستلام'}
            </Body>
          </Stack>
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
                  <Button key={`p-${a.serviceAreaId}`} compact selected={pickup.areaId === a.serviceAreaId}
                    variant={pickup.areaId === a.serviceAreaId ? 'tonal' : 'secondary'} disabled={locked}
                    onPress={() => { if (pickup.areaId !== a.serviceAreaId) onChangeArea('pickup', a.serviceAreaId); }}>
                    {`${a.cityName} — ${a.serviceAreaName}`}
                  </Button>
                ))}
              </Row>
            </Stack>
          ) : null}
          <Field label="عنوان الاستلام" value={pickup.address} onChangeText={address => onChangeLocation('pickup', pickup.areaId, address)} maxLength={240} disabled={locked} />
          <Field label="تفاصيل الوصول للاستلام (اختياري)" value={pickup.accessNote} onChangeText={note => onSetAccessNote('pickup', note)} maxLength={160} disabled={locked} />
          <LocationPinPicker locationKey={JSON.stringify([pickup.areaId, pickup.address])}
            label="اختيار نقطة الاستلام من الخريطة" latitudeLabel="خط عرض الاستلام" longitudeLabel="خط طول الاستلام"
            disabled={locked} latitude={pickup.latitude} longitude={pickup.longitude}
            onSelect={(lat, lng) => onSetPin('pickup', lat, lng)} />
        </Stack>
      </Card>

      <Card elevated testID="parcel-dropoff-section">
        <Stack gap="md" background="surface" borderWidth={1} borderColor="border" radius="card" padding="lg">
          <Stack gap="xs">
            <SectionTitle>٢ · التسليم</SectionTitle>
            <Body role="status" size="caption" color={dropoffPin ? 'success' : 'warning'}>
              {dropoffPin ? 'نقطة التسليم محددة' : 'أكمل العنوان وحدد نقطة التسليم'}
            </Body>
          </Stack>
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
                  <Button key={`d-${a.serviceAreaId}`} compact selected={dropoff.areaId === a.serviceAreaId}
                    variant={dropoff.areaId === a.serviceAreaId ? 'tonal' : 'secondary'} disabled={locked}
                    onPress={() => { if (dropoff.areaId !== a.serviceAreaId) onChangeArea('dropoff', a.serviceAreaId); }}>
                    {`${a.cityName} — ${a.serviceAreaName}`}
                  </Button>
                ))}
              </Row>
            </Stack>
          ) : null}
          <Field label="عنوان التسليم" value={dropoff.address} onChangeText={address => onChangeLocation('dropoff', dropoff.areaId, address)} maxLength={240} disabled={locked} />
          <Field label="تفاصيل الوصول للتسليم (اختياري)" value={dropoff.accessNote} onChangeText={note => onSetAccessNote('dropoff', note)} maxLength={160} disabled={locked} />
          <LocationPinPicker locationKey={JSON.stringify([dropoff.areaId, dropoff.address])}
            label="اختيار نقطة التسليم من الخريطة" latitudeLabel="خط عرض التسليم" longitudeLabel="خط طول التسليم"
            disabled={locked} latitude={dropoff.latitude} longitude={dropoff.longitude}
            onSelect={(lat, lng) => onSetPin('dropoff', lat, lng)} />
          <Button variant="secondary" disabled={locked || (!pickup.address && !dropoff.address)} onPress={onSwapLocations}>
            تبديل الاستلام والتسليم
          </Button>
          <Body size="caption" color="muted">ينقل التبديل العنوانين وملاحظات الوصول والنقطتين، ويمسح اسم المستلم. أدخل اسم المستلم للعنوان الجديد.</Body>
        </Stack>
      </Card>

      <Card elevated testID="parcel-details-section">
        <Stack gap="md" background="surface" borderWidth={1} borderColor="border" radius="card" padding="lg">
          <SectionTitle>٣ · تفاصيل الغرض</SectionTitle>
          <Field label="اسم المستلم · مطلوب" value={recipientName} onChangeText={setRecipientName} maxLength={100} disabled={locked} />
          <Field label="وصف الغرض · مطلوب" value={description} onChangeText={setDescription} maxLength={200} disabled={locked} />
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
        </Stack>
      </Card>

      <Card elevated testID="parcel-review-section">
        <Stack gap="md" padding="lg">
          <SectionTitle>٤ · المراجعة والإرسال</SectionTitle>
          <Body role="status" color="muted">{`الاستلام ${pickupPin ? 'محدد' : 'بحاجة إلى نقطة'} · التسليم ${dropoffPin ? 'محدد' : 'بحاجة إلى نقطة'}`}</Body>
          <Stack gap="xxs" background="tint" radius="medium" padding="md">
            <Body size="caption" color="muted">مسار الطلب</Body>
            <Body>{`من ${pickup.address || 'عنوان الاستلام غير مكتمل'}`}</Body>
            <Body>{`إلى ${dropoff.address || 'عنوان التسليم غير مكتمل'}`}</Body>
            <Body size="caption" color="muted">{`المستلم: ${recipientName || 'لم يُحدد بعد'} · الغرض: ${description || 'لم يُوصف بعد'}`}</Body>
            <Body size="caption" color="muted">{`التفاصيل: ${itemType ? itemTypeLabels[itemType] : 'النوع غير محدد'} · ${sizeClass ? sizeClassLabels[sizeClass] : 'الحجم غير محدد'} · ${typeof parsedWeight === 'number' ? formatParcelWeight(parsedWeight) : 'الوزن غير محدد'} · ${fragile ? 'قابل للكسر' : 'غير قابل للكسر'}`}</Body>
            {accessNotes.length ? <Body size="caption" color="muted">{`ملاحظات الوصول · ${accessNotes.join(' · ')}`}</Body> : null}
          </Stack>
          {parcelPolicy ? <Body role="status" color={policyDetailsReady ? 'success' : 'warning'}>
            {policyDetailsReady ? 'تفاصيل الغرض مطابقة لسياسة الخدمة.' : 'أكمل النوع والحجم والوزن المسموح قبل الإرسال.'}
          </Body> : null}
          <Body size="caption" color="muted">يُرسل الطلب للمشغّل للمراجعة. لا يُعتمد عرض السعر قبل موافقتك.</Body>
          <Body size="caption" color="muted">اختر نقطة لكل عنوان أو أدخل إحداثياتها يدويًا. لا نطلب صلاحية موقع الجهاز.</Body>
          {savedAddresses.failed ? (
            <Button compact variant="ghost" disabled={busy} onPress={savedAddresses.retry}>إعادة تحميل العناوين المحفوظة</Button>
          ) : null}
          <Button variant="primary"
            disabled={busy || restoring || storageBlocked || (!hasPending && (!canSubmitLocations || !pickupPin || !dropoffPin || parcelPolicy === undefined))}
            onPress={onSubmit}>
            {checkpointId ? 'إعادة محاولة الطلب نفسه' : 'إرسال طلب وصل لي'}
          </Button>
          {checkpointId || storageBlocked ? (
            <Button variant="ghost" disabled={busy || restoring} onPress={onRestore}>تحقّق من حالة الطلب المحفوظ</Button>
          ) : null}
          {recoveryMessage ? <Banner tone="warning" role="alert">{recoveryMessage}</Banner> : null}
          {notice ? <Banner tone="success">{notice}</Banner> : null}
          {error ? <Banner tone="warning" role="alert">{error}</Banner> : null}
        </Stack>
      </Card>
    </Stack>
  );
}
