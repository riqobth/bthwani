import { useState } from 'react';
import { Body, Button, Field, ItemTitle, Row, SectionTitle, Stack } from '@bthwani/ui-expo/components';
import { AddressLocation } from '@bthwani/ui-expo/address-location';
import { validDraftText, type ActiveServiceArea, type CustomerAddress } from '@bthwani/api-client';
import type { Commit } from '@bthwani/ui-expo/delivery-board';

type Props = {
 addresses: CustomerAddress[];
 addressesReady: boolean;
 serviceAreas: ActiveServiceArea[];
 serviceAreasReady: boolean;
 busy: boolean;
 commit: Commit;
};

export function AddressesPanel({ addresses, addressesReady, serviceAreas, serviceAreasReady, busy, commit }: Props) {
 const [expanded, setExpanded] = useState(false);
 const [editingId, setEditingId] = useState<number | null>(null);
 const [editingRevision, setEditingRevision] = useState<string>('1');
 const [label, setLabel] = useState('');
 const [serviceAreaId, setServiceAreaId] = useState<number | undefined>(() =>
  serviceAreas.length === 1 ? serviceAreas[0]?.serviceAreaId : undefined,
 );
 const [recipientName, setRecipientName] = useState('');
 const [address, setAddress] = useState('');
 const [isDefault, setIsDefault] = useState(false);
 const [confirmDeleteId, setConfirmDeleteId] = useState<number | null>(null);

 function resetForm() {
  setEditingId(null);
  setEditingRevision('1');
  setLabel('');
  setServiceAreaId(serviceAreas.length === 1 ? serviceAreas[0]?.serviceAreaId : undefined);
  setRecipientName('');
  setAddress('');
  setIsDefault(addresses.length === 0);
 }

 function startEdit(item: CustomerAddress) {
  setExpanded(true);
  setEditingId(item.id);
  setEditingRevision(item.revision);
  setLabel(item.label);
  setServiceAreaId(item.serviceAreaId);
  setRecipientName(item.recipientName);
  setAddress(item.address);
  setIsDefault(item.isDefault);
  setConfirmDeleteId(null);
 }

 const trimmedLabel = label.trim();
 const trimmedRecipient = recipientName.trim();
 const trimmedAddress = address.trim();
 const formValid =
  addressesReady && serviceAreasReady && serviceAreaId !== undefined &&
  serviceAreas.some(a => a.serviceAreaId === serviceAreaId) &&
  trimmedLabel.length > 0 && Array.from(trimmedLabel).length <= 60 && validDraftText(trimmedLabel) &&
  trimmedRecipient.length > 0 && Array.from(trimmedRecipient).length <= 100 && validDraftText(trimmedRecipient) &&
  trimmedAddress.length > 0 && Array.from(trimmedAddress).length <= 240 && validDraftText(trimmedAddress);

 function saveAddress() {
  if (!formValid || serviceAreaId === undefined) return;
  const payload = {
   label: trimmedLabel,
   serviceAreaId,
   recipientName: trimmedRecipient,
   address: trimmedAddress,
   isDefault,
  };
  commit(async (client, session) => {
   if (editingId !== null) {
    await client.updateCustomerAddress(session, editingId, { ...payload, revision: editingRevision });
    resetForm();
    return 'تم تحديث العنوان المحفوظ.';
   }
   await client.createCustomerAddress(session, payload);
   resetForm();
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
   if (editingId === item.id) resetForm();
   return `تم حذف العنوان «${item.label}».`;
  }, 'تعذّر حذف العنوان. راجع القائمة المحدّثة.');
 }

 return (
  <Stack testID="customer-addresses-panel" gap="md" padding="lg" radius="card" background="surface" borderWidth={1} borderColor="border">
   <Row alignItems="center" gap="sm" flexWrap="wrap">
    <SectionTitle align="right">{addressesReady ? `عناويني المحفوظة (${addresses.length})` : 'عناويني المحفوظة'}</SectionTitle>
    <Button
     compact
     variant="tonal"
     disabled={busy || !addressesReady || !serviceAreasReady}
     expanded={expanded}
     onPress={() => {
      const next = !expanded;
      setExpanded(next);
      if (next && editingId === null) resetForm();
     }}
    >
     {expanded ? 'إخفاء نموذج العنوان' : 'عنوان توصيل جديد'}
    </Button>
   </Row>

   {!addressesReady ? <Body align="right" role="status" color="warning">تعذّر تحميل عناوينك المحفوظة. استخدم تحديث الآن.</Body> : null}
   {addressesReady && !serviceAreasReady ? <Body align="right" role="status" color="warning">تعذّر تحميل مناطق الخدمة. استخدم تحديث الآن.</Body> : null}
   {addressesReady && !addresses.length ? (
    <Body align="right" color="muted">لا توجد عناوين توصيل محفوظة بعد.</Body>
   ) : addressesReady ? (
    <Stack gap="sm">
     {addresses.map(item => (
      <Stack key={item.id} testID={`saved-address-${item.id}`} gap="xs" padding="md" radius="control" background="tint" borderWidth={1} borderColor="border">
       <Row alignItems="center" gap="xs" flexWrap="wrap">
        <ItemTitle align="right">{item.label}</ItemTitle>
        {item.isDefault ? <Body color="accent" emphasis="strong">· افتراضي</Body> : null}
       </Row>
       <Body align="right" color="muted">{item.cityName} — {item.serviceAreaName}</Body>
       <Body align="right">{item.recipientName} · {item.address}</Body>
       {!item.serviceAreaActive ? (
        <Body align="right" color="warning" role="alert">منطقة الخدمة لهذا العنوان غير مفعّلة حاليًا. حدّثه لاختيار منطقة نشطة.</Body>
       ) : null}
       <Row gap="xs" flexWrap="wrap">
        {!item.isDefault && item.serviceAreaActive ? (
         <Button compact variant="secondary" disabled={busy} onPress={() => setDefaultAddress(item)}>تعيين كافتراضي</Button>
        ) : null}
        <Button compact variant="ghost" disabled={busy || !serviceAreasReady} onPress={() => startEdit(item)}>تعديل</Button>
        {confirmDeleteId === item.id ? (
         <>
          <Button compact variant="danger" disabled={busy} onPress={() => removeAddress(item)}>تأكيد الحذف</Button>
          <Button compact variant="ghost" disabled={busy} onPress={() => setConfirmDeleteId(null)}>إلغاء</Button>
         </>
        ) : (
         <Button compact variant="danger" disabled={busy} onPress={() => setConfirmDeleteId(item.id)}>حذف</Button>
        )}
       </Row>
      </Stack>
     ))}
    </Stack>
   ) : null}

   {expanded && addressesReady && serviceAreasReady ? (
    <Stack testID="address-form" gap="sm" borderTopWidth={1} borderColor="border" padding="sm">
     <ItemTitle align="right">{editingId !== null ? 'تعديل العنوان' : 'إضافة عنوان توصيل'}</ItemTitle>
     <Field align="right" aria-label="تسمية العنوان" placeholder="مثال: المنزل أو العمل" maxLength={60} value={label} disabled={busy} onChangeText={setLabel} />
     <Body align="right" color="muted">اختر منطقة الخدمة. عند تغييرها، اكتب عنوان الشارع من جديد.</Body>
     {!serviceAreas.length ? (
      <Body align="right" color="warning">لا توجد مناطق خدمة مفعّلة حاليًا.</Body>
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
           if (serviceAreaId !== undefined && serviceAreaId !== area.serviceAreaId) setAddress('');
           setServiceAreaId(area.serviceAreaId);
          }}
         >
          {`${area.cityName} — ${area.serviceAreaName}`}
         </Button>
        );
       })}
      </Row>
     )}
     <Field align="right" aria-label="اسم المستلم المحفوظ" placeholder="اسم المستلم" maxLength={100} value={recipientName} disabled={busy} onChangeText={setRecipientName} />
     <Field align="right" aria-label="عنوان التوصيل المحفوظ" placeholder="الشارع، المبنى، المعلم القريب" maxLength={240} value={address} disabled={busy} onChangeText={setAddress} />
     {serviceAreaId!==undefined?<AddressLocation key={String(editingId)+':'+serviceAreaId} disabled={busy} onApply={setAddress}/>:null}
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
       {editingId !== null ? 'حفظ التعديلات' : 'حفظ العنوان'}
      </Button>
      {editingId !== null ? (
       <Button variant="ghost" disabled={busy} onPress={resetForm}>إلغاء التعديل</Button>
      ) : null}
     </Row>
    </Stack>
   ) : null}
  </Stack>
 );
}
