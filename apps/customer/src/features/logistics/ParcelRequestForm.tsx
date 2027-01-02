import { useState } from 'react';
import Feather from '@expo/vector-icons/Feather';
import { Pressable, useWindowDimensions } from 'react-native';
import { radii } from '@bthwani/design-system';
import { useDesignTheme } from '@bthwani/ui/theme';
import type { ActiveServiceArea, CustomerAddress } from '@bthwani/api-client';
import { Banner, Body, Button, Field, Row, SectionTitle, Stack } from '@bthwani/ui/components';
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
  onChangeAddress: (side: 'pickup' | 'dropoff', address: string) => void;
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

type Side = 'pickup' | 'dropoff';
type Page = { kind: 'main' | 'details' | 'notes' | 'type' };
type LocationEditor = { side: Side; kind: 'pin' | 'saved' | 'area' };

function ParcelAddressField({ label, address, selected, expanded, disabled, onChange, onPin }: {
  label: string;
  address: string;
  selected: boolean;
  expanded: boolean;
  disabled: boolean;
  onChange: (address: string) => void;
  onPin: () => void;
}) {
  const theme = useDesignTheme();
  return <Row gap="sm" alignItems="flex-end">
    <Stack flex={1}>
      <Field label={`عنوان ${label}`} value={address} onChangeText={onChange}
        placeholder={`أدخل عنوان ${label}`} maxLength={240} disabled={disabled} />
    </Stack>
    <Pressable accessibilityRole="button" accessibilityLabel={`تحديد موقع ${label}`}
      accessibilityHint={selected ? 'تم تحديد النقطة' : 'اختر نقطة الموقع'}
      accessibilityState={{ expanded, disabled }} aria-expanded={expanded}
      disabled={disabled} onPress={onPin}
      style={({ pressed }) => ({
        width: 48, height: 48, borderRadius: radii.control, borderWidth: 1,
        borderColor: selected ? theme.accent : theme.controlBorder,
        backgroundColor: selected || pressed ? theme.tint : theme.surface,
        alignItems: 'center', justifyContent: 'center',
      })}>
      <Feather name="map-pin" size={22} color={selected ? theme.accent : theme.text} accessible={false} />
    </Pressable>
  </Row>;
}

export function ParcelRequestForm({
  areaRead, areas, savedAddresses, pickup, dropoff, pickupPin, dropoffPin,
  canSubmitLocations, onSwapLocations, onReload, onSelectAddress, onChangeArea,
  onChangeAddress, onSetAccessNote, onSetPin, recipientName, setRecipientName,
  description, setDescription, busy, loading, restoring, storageBlocked,
  hasPending, checkpointId, recoveryMessage, notice, error, onSubmit, onRestore,
}: Props) {
  const { width, height, fontScale } = useWindowDimensions();
  const [page, setPage] = useState<Page>({ kind: 'main' });
  const [listIndex, setListIndex] = useState(0);
  const [editor, setEditor] = useState<LocationEditor | null>(null);
  const [dismissed, setDismissed] = useState('');
  const locked = busy || hasPending;
  const compact = height / fontScale < 700 || width / fontScale < 340;
  const focusLocation = !!editor && height / fontScale < 800;
  const main = () => setPage({ kind: 'main' });
  const editLocation = (side: Side, kind: LocationEditor['kind']) => {
    setListIndex(0);
    setEditor(current => current?.side === side && current.kind === kind ? null : { side, kind });
  };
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
  const back = (target: () => void = main) => <Button compact variant="secondary" onPress={target}>رجوع</Button>;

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

  function locationField(side: Side) {
    const location = side === 'pickup' ? pickup : dropoff;
    const pin = side === 'pickup' ? pickupPin : dropoffPin;
    const label = sideLabel(side);
    const area = areas.find(item => item.serviceAreaId === location.areaId);
    const currentEditor = editor?.side === side ? editor.kind : null;
    const list = currentEditor === 'saved' ? eligible : areas;
    const pageSize = compact ? 1 : 3;
    const pages = Math.max(1, Math.ceil(list.length / pageSize));
    return <Stack gap="xs" testID={`parcel-${side}-section`}>
      <ParcelAddressField label={label} address={location.address} selected={!!pin} expanded={currentEditor === 'pin'}
        disabled={locked} onChange={address => {
          setEditor(null);
          onChangeAddress(side, address);
        }} onPin={() => editLocation(side, 'pin')} />
      {currentEditor === 'pin' ? <Stack gap="xs" padding="sm" radius="control" borderWidth={1} borderColor="border">
        <LocationPinPicker locationKey={JSON.stringify([location.areaId, location.address])}
          label={`تحديد موقع ${label}`} latitudeLabel="خط العرض" longitudeLabel="خط الطول"
          disabled={locked} latitude={location.latitude} longitude={location.longitude}
          openMapInitially compactMap={compact} onSelect={(lat, lng) => onSetPin(side, lat, lng)}
          onComplete={() => setEditor(null)} onCancel={() => setEditor(null)} />
        {pin ? <Button compact variant="primary" onPress={() => setEditor(null)}>تم تحديد النقطة</Button> : null}
        {eligible.length ? <Button compact variant="secondary" onPress={() => editLocation(side, 'saved')}>اختيار عنوان محفوظ</Button> : null}
        {savedAddresses.failed ? <Button compact variant="secondary" onPress={savedAddresses.retry}>إعادة تحميل العناوين</Button> : null}
        <Button compact variant="secondary" onPress={() => setEditor(null)}>إغلاق تحديد الموقع</Button>
      </Stack> : null}
      {areas.length > 1 && currentEditor !== 'saved' ? <Button compact variant="secondary" disabled={locked}
        onPress={() => editLocation(side, 'area')}>{area ? `${area.cityName} — ${area.serviceAreaName}` : 'اختيار منطقة الخدمة'}</Button> : null}
      {currentEditor === 'saved' || currentEditor === 'area' ? <Stack gap="xs">
        {currentEditor === 'saved' ? eligible.slice(listIndex * pageSize, (listIndex + 1) * pageSize).map(item =>
          <Button key={item.id} variant="secondary" disabled={locked} onPress={() => {
            onSelectAddress(side, item);
            const [lat, lng] = savedAddressPin(item);
            setEditor(lat && lng ? null : { side, kind: 'pin' });
          }}>{`${item.label} · ${item.address}`}</Button>
        ) : areas.slice(listIndex * pageSize, (listIndex + 1) * pageSize).map(item =>
          <Button key={item.serviceAreaId} variant="secondary" disabled={locked} onPress={() => {
            onChangeArea(side, item.serviceAreaId);
            setEditor({ side, kind: 'pin' });
          }}>{`${item.cityName} — ${item.serviceAreaName}`}</Button>
        )}
        {pages > 1 ? <Row gap="sm" alignItems="center" justifyContent="space-between">
          <Button compact disabled={listIndex === 0} onPress={() => setListIndex(i => i - 1)}>السابق</Button>
          <Body>{listIndex + 1} / {pages}</Body>
          <Button compact disabled={listIndex + 1 >= pages} onPress={() => setListIndex(i => i + 1)}>التالي</Button>
        </Row> : null}
        <Button compact variant="secondary" onPress={() => setEditor(null)}>إغلاق</Button>
      </Stack> : null}
    </Stack>;
  }

  return <Stack flex={1} gap="sm" testID="customer-parcel-request-form">
    {areaRead.status !== 'ready' ? <TransportAreaStatus read={areaRead} disabled={busy} onRetry={onReload}/> : null}
    {localSimulation && !focusLocation ? compact
      ? <Button variant="secondary" disabled={locked} onPress={() => setPage({ kind: 'type' })}>نوع الغرض</Button>
      : <ParcelItemSuggestions description={description} onChange={setDescription} disabled={locked} />
      : null}
    <Stack gap="xs" testID="parcel-route-section">
      <Body emphasis="strong">المواقع</Body>
      {locationField('pickup')}
      {locationField('dropoff')}
      {pickupPin && dropoffPin && pickup.address.trim() && dropoff.address.trim() ?
        <Button compact variant="secondary" disabled={locked} onPress={onSwapLocations}>تبديل المكانين</Button> : null}
    </Stack>
    {!compact && !focusLocation ? <Stack testID="parcel-details-section" gap="sm">{details}</Stack> : null}
    {!focusLocation ? <Button compact variant="ghost" disabled={locked} onPress={() => setPage({ kind: 'notes' })}>إضافة تفاصيل وصول اختيارية</Button> : null}
    {!focusLocation && (pickup.accessNote || dropoff.accessNote) ? <Body size="caption" color="muted">
      تفاصيل الوصول مضافة
    </Body> : null}
    {!focusLocation ? <Stack flex={1}/> : null}
    {!focusLocation ? compact && !hasPending ? <Button variant="primary" disabled={locked || !canSubmitLocations || !pickupPin || !dropoffPin}
      onPress={() => setPage({ kind: 'details' })}>متابعة</Button> : submit : null}
    {checkpointId || storageBlocked ? <Button compact variant="secondary" disabled={busy || restoring} onPress={onRestore}>تحقق من حالة الطلب</Button> : null}
    {loading ? <Body size="caption" color="muted">جارٍ تحديث مناطق الخدمة…</Body> : null}
  </Stack>;
}
