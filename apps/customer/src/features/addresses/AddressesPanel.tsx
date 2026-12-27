import { useState } from 'react';
import { Badge, Banner, Body, Button, Card, EmptyState, Field, ItemTitle, Row, SectionTitle, Stack } from '@bthwani/ui-expo/components';
import { AddressLocation } from '@bthwani/ui-expo/address-location';
import { parseCoordinatePairInput, validDraftText, type ActiveServiceArea, type CustomerAddress } from '@bthwani/api-client';
import { AddressBellPanel } from './AddressBellPanel';
import type { ProductClient as Client } from '@bthwani/api-client';
import type {Session} from '@bthwani/api-client';
import { LocationPinPicker } from '@bthwani/ui-expo/location-pin-picker';
import type { Commit } from '@bthwani/ui-expo/delivery-board';

type Props = {
 client?:Client;
 session?:Session;
 addresses: CustomerAddress[];
 addressesReady: boolean;
 serviceAreas: ActiveServiceArea[];
 serviceAreasReady: boolean;
 busy: boolean;
 commit: Commit;
};

export function AddressesPanel({ client,session,addresses, addressesReady, serviceAreas, serviceAreasReady, busy, commit }: Props) {
 const [editor, setEditor] = useState<{kind:'new'}|{kind:'edit'; id:number; revision:string}>();
 const editing = editor?.kind === 'edit' ? editor : undefined;
 const adding = editor?.kind === 'new';
 const [label, setLabel] = useState('');
 const [serviceAreaId, setServiceAreaId] = useState<number | undefined>(() =>
  serviceAreas.length === 1 ? serviceAreas[0]?.serviceAreaId : undefined,
 );
 const [recipientName, setRecipientName] = useState('');
 const [address, setAddress] = useState('');
 const [latitude,setLatitude]=useState('');
 const [longitude,setLongitude]=useState('');
 function clearPin(){setLatitude('');setLongitude('');}
 const [isDefault, setIsDefault] = useState(false);
 const [confirmDeleteId, setConfirmDeleteId] = useState<number | null>(null);

 function startNew() {
  setEditor({kind:'new'});
  setConfirmDeleteId(null);
  setLabel('');
  setServiceAreaId(serviceAreas.length === 1 ? serviceAreas[0]?.serviceAreaId : undefined);
  setRecipientName('');
  setAddress('');
  clearPin();
  setIsDefault(addresses.length === 0);
 }

 function startEdit(item: CustomerAddress) {
  setEditor({kind:'edit', id:item.id, revision:item.revision});
  setLabel(item.label);
  setServiceAreaId(item.serviceAreaId);
  setRecipientName(item.recipientName);
  setAddress(item.address);
  setLatitude(item.latitude==null?'':String(item.latitude));
  setLongitude(item.longitude==null?'':String(item.longitude));
  setIsDefault(item.isDefault);
  setConfirmDeleteId(null);
 }

 const trimmedLabel = label.trim();
 const trimmedRecipient = recipientName.trim();
 const trimmedAddress = address.trim();
 const pin=parseCoordinatePairInput(latitude,longitude);
 const formValid =
  pin!=='invalid' && addressesReady && serviceAreasReady && serviceAreaId !== undefined &&
  serviceAreas.some(a => a.serviceAreaId === serviceAreaId) &&
  trimmedLabel.length > 0 && Array.from(trimmedLabel).length <= 60 && validDraftText(trimmedLabel) &&
  trimmedRecipient.length > 0 && Array.from(trimmedRecipient).length <= 100 && validDraftText(trimmedRecipient) &&
  trimmedAddress.length > 0 && Array.from(trimmedAddress).length <= 240 && validDraftText(trimmedAddress);

 function saveAddress() {
  if (!editor || !formValid || serviceAreaId === undefined) return;
  const payload = {
   label: trimmedLabel,
   serviceAreaId,
   recipientName: trimmedRecipient,
   address: trimmedAddress,
   isDefault,
   latitude:pin.lat,longitude:pin.lng,
  };
  commit(async (client, session) => {
   if (editing) {
    await client.updateCustomerAddress(session, editing.id, { ...payload, revision: editing.revision });
    setEditor(undefined);
    return 'تم تحديث العنوان المحفوظ.';
   }
   await client.createCustomerAddress(session, payload);
   setEditor(undefined);
   return 'تم حفظ العنوان الجديد.';
  }, 'تعذّر حفظ العنوان. راجع البيانات وحاول مرة أخرى.');
 }

 function setDefaultAddress(item: CustomerAddress) {
  commit(async (client, session) => {
   await client.updateCustomerAddress(session, item.id, {
    label: item.label,
    serviceAreaId: item.serviceAreaId,
    address: item.address,
    recipientName: item.recipientName,
    isDefault: true,
    revision: item.revision,
   });
   return `تم تعيين «${item.label}» كعنوان افتراضي.`;
  }, 'تعذّر تعيين العنوان الافتراضي.');
 }

 function removeAddress(item: CustomerAddress) {
  commit(async (client, session) => {
   await client.deleteCustomerAddress(session, item.id, item.revision);
   setConfirmDeleteId(null);
   return `تم حذف العنوان «${item.label}».`;
  }, 'تعذّر حذف العنوان. راجع القائمة المحدّثة.');
 }

 const form = editor && addressesReady && serviceAreasReady ? (
    <Stack testID="address-form" gap="sm" borderTopWidth={1} borderColor="border" padding="sm">
     <ItemTitle>{editing ? 'تعديل العنوان' : 'إضافة عنوان توصيل'}</ItemTitle>
     <Field aria-label="تسمية العنوان" placeholder="مثال: المنزل أو العمل" maxLength={60} value={label} disabled={busy} onChangeText={setLabel} />
     <Body color="muted">اختر منطقة الخدمة. عند تغييرها، اكتب عنوان الشارع من جديد.</Body>
     {!serviceAreas.length ? (
      <Body color="warning">لا توجد مناطق خدمة مفعّلة حاليًا.</Body>
     ) : (
      <Row gap="xs" flexWrap="wrap">
       {serviceAreas.map(area => {
        const selected = serviceAreaId === area.serviceAreaId;
        return (
         <Button
          key={area.serviceAreaId}
          compact
          selected={selected}
          variant={selected ? 'primary' : 'secondary'}
          disabled={busy}
          onPress={() => {
           if (serviceAreaId !== undefined && serviceAreaId !== area.serviceAreaId) {setAddress('');clearPin();}
           setServiceAreaId(area.serviceAreaId);
          }}
         >
          {`${area.cityName} — ${area.serviceAreaName}`}
         </Button>
        );
       })}
      </Row>
     )}
     <Field aria-label="اسم المستلم المحفوظ" placeholder="اسم المستلم" maxLength={100} value={recipientName} disabled={busy} onChangeText={setRecipientName} />
     <Field aria-label="عنوان التوصيل المحفوظ" placeholder="الشارع، المبنى، المعلم القريب" maxLength={240} value={address} disabled={busy} onChangeText={value=>{setAddress(value);clearPin()}} />
     {serviceAreaId!==undefined?<Stack gap="sm">
      <AddressLocation key={String(editing?.id ?? 'new')+':'+serviceAreaId} disabled={busy}
       expectedCity={serviceAreas.find(area=>area.serviceAreaId===serviceAreaId)?.cityName} onApply={value=>{setAddress(value);clearPin()}}/>
      <LocationPinPicker label="تحديد نقطة التوصيل على الخريطة" locationKey={String(editing?.id ?? 'new')+':'+serviceAreaId}
       latitudeLabel="خط عرض العنوان" longitudeLabel="خط طول العنوان" disabled={busy}
       latitude={latitude} longitude={longitude} onSelect={(lat,lon)=>{setLatitude(lat);setLongitude(lon)}}/>
      {pin==='invalid'?<Body color="warning" role="status">أدخل إحداثيين صالحين معًا.</Body>:null}
      {latitude||longitude?<Button compact variant="ghost" disabled={busy} onPress={clearPin}>إزالة نقطة التوصيل</Button>:null}
     </Stack>:null}
     <Button
      compact
      selected={isDefault}
      variant={isDefault ? 'tonal' : 'secondary'}
      disabled={busy}
      onPress={() => setIsDefault(v => !v)}
     >
      {isDefault ? 'العنوان الافتراضي: نعم' : 'تعيين كعنوان افتراضي'}
     </Button>
     <Row gap="sm" flexWrap="wrap">
      <Button variant="primary" disabled={busy || !formValid} onPress={saveAddress}>
       {editing ? 'حفظ التعديلات' : 'حفظ العنوان'}
      </Button>
      <Button variant="ghost" disabled={busy} onPress={()=>setEditor(undefined)}>
       {editing ? 'إلغاء التعديل' : 'إلغاء إضافة العنوان'}
      </Button>
     </Row>
    </Stack>
   ) : null;

 return (
  <Card testID="customer-addresses-panel" gap="md" padding="lg">
   <Row alignItems="center" gap="sm" flexWrap="wrap">
    <SectionTitle>{addressesReady ? `عناويني المحفوظة (${addresses.length})` : 'عناويني المحفوظة'}</SectionTitle>
    <Button
     compact
     variant="tonal"
     disabled={busy || !!editing || !addressesReady || !serviceAreasReady}
     expanded={adding}
     onPress={()=>adding ? setEditor(undefined) : startNew()}
    >
     {adding ? 'إغلاق نموذج العنوان' : 'عنوان توصيل جديد'}
    </Button>
   </Row>

   {!addressesReady ? <Banner tone="warning" role="status">تعذّر تحميل عناوينك المحفوظة. استخدم تحديث الآن.</Banner> : null}
   {addressesReady && !serviceAreasReady ? <Banner tone="warning" role="status">تعذّر تحميل مناطق الخدمة. استخدم تحديث الآن.</Banner> : null}
   {adding ? form : null}
   {addressesReady && !addresses.length ? (
    <EmptyState title="لا توجد عناوين توصيل محفوظة بعد." description="أضف عنوان توصيل لتسهيل إتمام طلباتك." />
   ) : addressesReady ? (
    <Stack gap="sm">
     {addresses.map(item => (
      <Card key={item.id} testID={`saved-address-${item.id}`} gap="xs" padding="md" elevated={item.isDefault}>
       <Row alignItems="center" gap="xs" flexWrap="wrap">
        <ItemTitle>{item.label}</ItemTitle>
        {item.isDefault ? <Badge tone="accent">افتراضي</Badge> : null}
       </Row>
       <Body color="muted">{item.cityName} — {item.serviceAreaName}</Body>
       <Body>{item.recipientName} · {item.address}</Body>
       {!item.serviceAreaActive ? (
        <Body color="warning" role="alert">منطقة الخدمة لهذا العنوان غير مفعّلة حاليًا. حدّثه لاختيار منطقة نشطة.</Body>
       ) : null}
       <Row gap="xs" flexWrap="wrap">
        {!item.isDefault && item.serviceAreaActive ? (
         <Button compact variant="secondary" disabled={busy || !!editor} onPress={() => setDefaultAddress(item)}>تعيين كافتراضي</Button>
        ) : null}
        {confirmDeleteId === item.id ? (
         <>
          <Button compact variant="danger" disabled={busy} onPress={() => removeAddress(item)}>تأكيد الحذف</Button>
          <Button compact variant="ghost" disabled={busy} onPress={() => setConfirmDeleteId(null)}>إلغاء</Button>
         </>
        ) : (
         <Button compact variant="danger" disabled={busy || !!editor} onPress={() => setConfirmDeleteId(item.id)}>حذف</Button>
        )}
        <Button compact variant="ghost" expanded={editing?.id === item.id}
         disabled={busy || !serviceAreasReady || (!!editor && editing?.id !== item.id)}
         onPress={()=>editing?.id === item.id ? setEditor(undefined) : startEdit(item)}>
         {editing?.id === item.id ? 'إغلاق التعديل' : 'تعديل'}
        </Button>
       </Row>
       {editing?.id === item.id ? form : null}
       {client&&session&&!editor?<AddressBellPanel client={client} session={session} id={item.id}/>:null}
      </Card>
     ))}
    </Stack>
   ) : null}
  </Card>
 );
}
