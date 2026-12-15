import { useState } from 'react';
import { Button, SectionTitle, Field, Body, Stack } from '@bthwani/ui-expo/components';
import { parseIntegerInput, type StoreCaptain } from '@bthwani/api-client';

type Props = {
 captains: StoreCaptain[];
 busy: boolean;
 onSetCaptain: (personId: number, active: boolean) => Promise<boolean>;
};

export function CaptainsPanel({ captains, busy, onSetCaptain }: Props) {
 const [personInput, setPersonInput] = useState('');
 const [inputError, setInputError] = useState('');

 async function handleAdd() {
  const parsed = parseIntegerInput(personInput, 1, Number.MAX_SAFE_INTEGER);
  if (parsed === null) {
   setInputError('أدخل رقم كابتن صحيحًا.');
   return;
  }
  setInputError('');
  const ok = await onSetCaptain(parsed, true);
  if (ok) {
   setPersonInput('');
  }
 }

 return (
  <Stack gap="md">
   <SectionTitle align="right">كباتن المتجر</SectionTitle>
   <Stack gap="sm" padding="md" borderWidth={1} borderColor="border" radius="medium">
    <Body align="right">ربط كابتن مقبول بالمتجر</Body>
    <Field
     align="right"
     direction="ltr"
     aria-label="رقم الكابتن"
     placeholder="رقم الشخص للكابتن"
     keyboardType="number-pad"
     value={personInput}
     onChangeText={val => {
      setPersonInput(val);
      if (inputError) setInputError('');
     }}
     disabled={busy}
    />
    {inputError ? (
     <Body align="right" accessibilityRole="alert">
      {inputError}
     </Body>
    ) : null}
    <Button variant="primary" disabled={busy || !personInput.trim()} onPress={() => void handleAdd()}>
     إضافة كابتن للمتجر
    </Button>
   </Stack>
   {captains.length === 0 ? (
    <Body align="right">لا يوجد كباتن مرتبطون بهذا المتجر بعد.</Body>
   ) : (
    captains.map(captain => (
     <Stack key={captain.personId} gap="sm" padding="md" borderWidth={1} borderColor="border" radius="medium">
      <Body align="right">
       كابتن رقم {captain.personId} — {captain.active ? 'نشط على المتجر' : 'موقوف على المتجر'}
      </Body>
      {!captain.captainActive ? (
       <Body align="right">حساب الكابتن موقوف من الإدارة.</Body>
      ) : null}
      <Button
       disabled={busy || (!captain.active && !captain.captainActive)}
       onPress={() => void onSetCaptain(captain.personId, !captain.active)}
      >
       {captain.active ? 'إيقاف الكابتن' : 'تفعيل الكابتن'}
      </Button>
     </Stack>
    ))
   )}
  </Stack>
 );
}
