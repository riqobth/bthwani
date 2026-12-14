import { useState } from 'react';
import { Button, H3, Input, Paragraph, YStack } from 'tamagui';
import type { StoreCaptain } from '../../../../../packages/api-client/src/index';

type Props = {
 captains: StoreCaptain[];
 busy: boolean;
 onSetCaptain: (personId: number, active: boolean) => Promise<boolean>;
};

export function CaptainsPanel({ captains, busy, onSetCaptain }: Props) {
 const [personInput, setPersonInput] = useState('');
 const [inputError, setInputError] = useState('');

 async function handleAdd() {
  const parsed = Number(personInput.trim());
  if (!Number.isSafeInteger(parsed) || parsed < 1) {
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
  <YStack gap="3">
   <H3 text="right">كباتن المتجر</H3>
   <YStack gap="2" p="3" borderWidth={1} borderColor="border-color" rounded="4">
    <Paragraph text="right">ربط كابتن مقبول بالمتجر</Paragraph>
    <Input
     text="right"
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
     <Paragraph text="right" accessibilityRole="alert">
      {inputError}
     </Paragraph>
    ) : null}
    <Button theme="accent" disabled={busy || !personInput.trim()} onPress={() => void handleAdd()}>
     إضافة كابتن للمتجر
    </Button>
   </YStack>
   {captains.length === 0 ? (
    <Paragraph text="right">لا يوجد كباتن مرتبطون بهذا المتجر بعد.</Paragraph>
   ) : (
    captains.map(captain => (
     <YStack key={captain.personId} gap="2" p="3" borderWidth={1} borderColor="border-color" rounded="4">
      <Paragraph text="right">
       كابتن رقم {captain.personId} — {captain.active ? 'نشط على المتجر' : 'موقوف على المتجر'}
      </Paragraph>
      {!captain.captainActive ? (
       <Paragraph text="right">حساب الكابتن موقوف من الإدارة.</Paragraph>
      ) : null}
      <Button
       disabled={busy || (!captain.active && !captain.captainActive)}
       onPress={() => void onSetCaptain(captain.personId, !captain.active)}
      >
       {captain.active ? 'إيقاف الكابتن' : 'تفعيل الكابتن'}
      </Button>
     </YStack>
    ))
   )}
  </YStack>
 );
}
