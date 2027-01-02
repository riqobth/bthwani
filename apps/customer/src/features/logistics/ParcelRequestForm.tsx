import { useState } from 'react';
import Feather from '@expo/vector-icons/Feather';
import { Pressable, Text, useWindowDimensions } from 'react-native';
import { radii, spacing } from '@bthwani/design-system';
import { useDesignTheme, useDesignTypography } from '@bthwani/ui/theme';
import type { ActiveServiceArea, CustomerAddress } from '@bthwani/api-client';
import { Banner, Body, Button, Card, Field, Row, SectionTitle, Stack } from '@bthwani/ui/components';
import { LocationPinPicker } from '@bthwani/ui/location-pin-picker';
import { localSimulation } from '@bthwani/ui/local-simulation';
import { ParcelItemSuggestions } from './ParcelItemSuggestions';
import { savedAddressPin } from '../addresses/saved-address-pin';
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

function ParcelLocationSummary({ label, address, expanded, disabled, onPress }: {
  label: string;
  address: string;
  expanded: boolean;
  disabled: boolean;
  onPress: () => void;
}) {
  const theme = useDesignTheme();
  const typography = useDesignTypography();
  return <Pressable accessibilityRole="button" accessibilityLabel={`تحديد موقع ${label}`}
    accessibilityHint={address || `اختر موقع ${label}`}
    accessibilityState={{ expanded, disabled }} aria-expanded={expanded}
    disabled={disabled} onPress={onPress}
    style={({ pressed }) => ({
      padding: spacing.sm, minHeight: 48, borderRadius: radii.control, borderWidth: 1,
      borderColor: expanded ? theme.accent : theme.controlBorder,
      backgroundColor: pressed || expanded ? theme.tint : theme.surface,
    })}>
    <Row gap="sm" alignItems="center">
      <Feather name="map-pin" size={20} color={theme.accent} accessible={false} />
      <Stack flex={1} gap="xs">
        <Body emphasis="strong">{label}</Body>
        <Text numberOfLines={1} style={[typography('caption'), { color: theme.muted }]}>
          {address || `اختر موقع ${label}`}
        </Text>
      </Stack>
      <Feather name={expanded ? 'chevron-up' : 'chevron-down'} size={18} color={theme.text} accessible={false} />
    </Row>
  </Pressable>;
}

type Side = 'pickup' | 'dropoff';
type Page = { kind: 'main' | 'details' | 'notes' | 'type' } |
  { kind: 'address' | 'pin' | 'saved' | 'area'; side: Side };

export function ParcelRequestForm({
  areaRead, areas, savedAddresses, pickup, dropoff, pickupPin, dropoffPin,
  canSubmitLocations, onSwapLocations, onReload, onSelectAddress, onChangeArea,
  onChangeLocation, onSetAccessNote, onSetPin, recipientName, setRecipientName,
  description, setDescription, busy, loading, restoring, storageBlocked,
  hasPending, checkpointId, recoveryMessage, notice, error, onSubmit, onRestore,
}: Props) {
  const { width, height, fontScale } = useWindowDimensions();
  const [page, setPage] = useState<Page>({ kind: 'main' });
  const [listIndex, setListIndex] = useState(0);
  const [dismissed, setDismissed] = useState('');
  const locked = busy || hasPending;
  const compact = height / fontScale < 700 || width / fontScale < 340;
  const main = () => setPage({ kind: 'main' });
  const go = (kind: 'address' | 'pin' | 'saved' | 'area', side: Side) => {
    setListIndex(0);
    setPage({ kind, side });
  };
  const location = 'side' in page ? (page.side === 'pickup' ? pickup : dropoff) : null;
  const pin = 'side' in page ? (page.side === 'pickup' ? pickupPin : dropoffPin) : null;
  const sideLabel = (side: Side) => side === 'pickup' ? 'الاستلام' : 'التسليم';
  const eligible = savedAddresses.addresses.filter(item =>
    item.serviceAreaActive && areas.some(area => area.serviceAreaId === item.serviceAreaId));
  const submitReady = canSubmitLocations && !!pickupPin && !!dropoffPin && !!recipientName.trim() && !!description.trim();
  const feedback = recoveryMessage || error || notice;
  const showFeedback = !!feedback && dismissed !== feedback;
  const submit = <Button variant="primary" disabled={busy || restoring || storageBlocked || (!hasPending && !submitReady)}
    onPress={() => { setDismissed(''); onSubmit(); }}>{checkpointId ? 'إعادة المحاولة' : 'إرسال طلب التوصيل'}</Button>;
  const details = <Stack gap="sm">
    <Field label="اسم المستلم" value={recipientName} onChangeText={setRecipientName} maxLength={100} disabled={locked} />
    <Field label="وصف الغرض" value={description} onChangeText={setDescription} maxLength={200} disabled={locked} />
  </Stack>;
  const back = (target: () => void = main) => <Button compact variant="ghost" onPress={target}>رجوع</Button>;

  if (showFeedback) return <Stack flex={1} gap="md" testID="customer-parcel-request-form">
    <SectionTitle>حالة الطلب</SectionTitle>
    <Banner tone={notice && !error && !recoveryMessage ? 'success' : 'warning'} role="status">{feedback}</Banner>
    {checkpointId || storageBlocked ? <Button variant="secondary" disabled={busy || restoring} onPress={onRestore}>تحقق من حالة الطلب</Button> : null}
    <Button onPress={() => { setDismissed(feedback); main(); }}>العودة للطلب</Button>
  </Stack>;

  if (page.kind === 'type') return <Stack flex={1} gap="md" testID="customer-parcel-request-form">
    {back()}
    <ParcelItemSuggestions expanded description={description} onChange={setDescription} disabled={locked} onSelected={main} />
  </Stack>;

  if (page.kind === 'details') return <Stack flex={1} gap="md" testID="customer-parcel-request-form">
    {back()}<SectionTitle>بيانات الطلب</SectionTitle>{details}<Stack flex={1}/>{submit}
  </Stack>;

  if (page.kind === 'notes') return <Stack flex={1} gap="md" testID="customer-parcel-request-form">
    {back()}<SectionTitle>تفاصيل الوصول</SectionTitle>
    <Field label="تفاصيل وصول الاستلام (اختياري)" value={pickup.accessNote}
      onChangeText={note => onSetAccessNote('pickup', note)} maxLength={160} disabled={locked} />
    <Field label="تفاصيل وصول التسليم (اختياري)" value={dropoff.accessNote}
      onChangeText={note => onSetAccessNote('dropoff', note)} maxLength={160} disabled={locked} />
    <Stack flex={1}/><Button onPress={main}>تم</Button>
  </Stack>;

  if ('side' in page && location) {
    const side = page.side;
    const label = sideLabel(side);
    const addressPage = () => go('address', side);
    const area = areas.find(item => item.serviceAreaId === location.areaId);
    const pageSize = compact ? 1 : 3;
    const list = page.kind === 'saved' ? eligible : areas;
    const pages = Math.max(1, Math.ceil(list.length / pageSize));
    return <Stack flex={1} gap="sm" testID="customer-parcel-request-form">
      {back(page.kind === 'address' ? main : addressPage)}
      <SectionTitle>{page.kind === 'pin' ? `نقطة ${label}` : page.kind === 'saved' ? 'العناوين المحفوظة' : page.kind === 'area' ? 'منطقة الخدمة' : `موقع ${label}`}</SectionTitle>
      {page.kind === 'address' ? <>
        {eligible.length ? <Button variant="secondary" disabled={locked} onPress={() => go('saved', side)}>اختيار عنوان محفوظ</Button> : null}
        {areas.length > 1 ? <Button variant="secondary" disabled={locked} onPress={() => go('area', side)}>{area ? `${area.cityName} — ${area.serviceAreaName}` : 'اختيار منطقة الخدمة'}</Button> : null}
        <Field label={side === 'pickup' ? 'عنوان الاستلام' : 'عنوان التسليم'} value={location.address}
          onChangeText={address => onChangeLocation(side, location.areaId, address)} maxLength={240} disabled={locked} />
        {savedAddresses.failed ? <Button variant="ghost" onPress={savedAddresses.retry}>إعادة تحميل العناوين</Button> : null}
        <Button variant="secondary" disabled={locked} onPress={() => go('pin', side)}>
          {pin ? 'تعديل نقطة الموقع' : 'تحديد نقطة الموقع'}
        </Button>
        <Stack flex={1}/>
        <Button variant="primary" disabled={locked || !pin || !location.address.trim() || !area} onPress={main}>تم تحديد {label}</Button>
      </> : page.kind === 'pin' ? <>
        <LocationPinPicker locationKey={JSON.stringify([location.areaId, location.address])}
          label={`تحديد موقع ${label}`} latitudeLabel="خط العرض" longitudeLabel="خط الطول"
          disabled={locked} latitude={location.latitude} longitude={location.longitude}
          onSelect={(lat, lng) => onSetPin(side, lat, lng)} />
        <Stack flex={1}/><Button variant="primary" disabled={locked || !pin} onPress={addressPage}>تأكيد النقطة</Button>
      </> : <>
        {page.kind === 'saved' ? eligible.slice(listIndex * pageSize, (listIndex + 1) * pageSize).map(item =>
          <Button key={item.id} variant="secondary" disabled={locked} onPress={() => {
            onSelectAddress(side, item);
            const [lat, lng] = savedAddressPin(item);
            if (lat && lng) main(); else addressPage();
          }}>{`${item.label} · ${item.address} · ${item.recipientName}`}</Button>
        ) : areas.slice(listIndex * pageSize, (listIndex + 1) * pageSize).map(item =>
          <Button key={item.serviceAreaId} variant="secondary" disabled={locked} onPress={() => {
            onChangeArea(side, item.serviceAreaId); addressPage();
          }}>{`${item.cityName} — ${item.serviceAreaName}`}</Button>
        )}
        {pages > 1 ? <Row gap="sm" alignItems="center" justifyContent="space-between">
          <Button compact disabled={listIndex === 0} onPress={() => setListIndex(i => i - 1)}>السابق</Button>
          <Body>{listIndex + 1} / {pages}</Body>
          <Button compact disabled={listIndex + 1 >= pages} onPress={() => setListIndex(i => i + 1)}>التالي</Button>
        </Row> : null}
      </>}
    </Stack>;
  }

  return <Stack flex={1} gap="sm" testID="customer-parcel-request-form">
    {areaRead.status !== 'ready' ? <TransportAreaStatus read={areaRead} disabled={busy} onRetry={onReload}/> : null}
    {localSimulation ? compact
      ? <Button variant="secondary" disabled={locked} onPress={() => setPage({ kind: 'type' })}>نوع الغرض</Button>
      : <ParcelItemSuggestions description={description} onChange={setDescription} disabled={locked} />
      : null}
    <Stack gap="xs" testID="parcel-route-section">
      <Body emphasis="strong">المواقع</Body>
      <Stack testID="parcel-pickup-section">
        <ParcelLocationSummary label="الاستلام" address={pickup.address} expanded={false} disabled={locked}
          onPress={() => go('address', 'pickup')} />
      </Stack>
      <Stack testID="parcel-dropoff-section">
        <ParcelLocationSummary label="التسليم" address={dropoff.address} expanded={false} disabled={locked}
          onPress={() => go('address', 'dropoff')} />
      </Stack>
      {pickupPin && dropoffPin && pickup.address.trim() && dropoff.address.trim() ?
        <Button compact variant="ghost" disabled={locked} onPress={onSwapLocations}>تبديل المكانين</Button> : null}
    </Stack>
    {!compact ? <Stack testID="parcel-details-section" gap="sm">{details}</Stack> : null}
    <Button compact variant="ghost" disabled={locked} onPress={() => setPage({ kind: 'notes' })}>إضافة تفاصيل وصول اختيارية</Button>
    {pickup.accessNote || dropoff.accessNote ? <Body size="caption" color="muted">
      تفاصيل الوصول مضافة
    </Body> : null}
    <Stack flex={1}/>
    {compact && !hasPending ? <Button variant="primary" disabled={locked || !canSubmitLocations || !pickupPin || !dropoffPin}
      onPress={() => setPage({ kind: 'details' })}>متابعة</Button> : submit}
    {checkpointId || storageBlocked ? <Button variant="ghost" disabled={busy || restoring} onPress={onRestore}>تحقق من حالة الطلب</Button> : null}
    {loading ? <Body size="caption" color="muted">جارٍ تحديث مناطق الخدمة…</Body> : null}
  </Stack>;
}
