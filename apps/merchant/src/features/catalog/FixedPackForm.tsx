import {useState} from 'react';
import {Button, H4, Input, Paragraph, XStack, YStack} from 'tamagui';
import {fixedPack,type FixedPack,type PackKind} from './fixed-pack';

const errors={
 invalid:'أدخل قياسات صحيحة وسعرًا صحيحًا، دون كسور أو تقريب.',
 stock_remainder:'الكمية المتاحة لا تنقسم إلى عبوات كاملة. أدخل كمية العبوات المتاحة فقط.',
 price_remainder:'سعر العبوة الناتج ليس عددًا صحيحًا من الوحدة النقدية الصغرى. اختر سعرًا أو حجمًا آخر.',
 range:'الكمية أو السعر الناتج يتجاوز الحدود المدعومة.'
};

export function FixedPackForm({busy,currency,onApply,onClose}:{busy:boolean;currency:string;onApply:(pack:FixedPack)=>void;onClose:()=>void}){
 const [kind,setKind]=useState<PackKind>('mass');
 const [size,setSize]=useState('');
 const [available,setAvailable]=useState('');
 const [rate,setRate]=useState('');
 const result=fixedPack(kind,size,available,rate);
 const base=kind==='mass'?'غ':'مل',standard=kind==='mass'?'كغ':'لتر';
 const touched=!!(size||available||rate);
 function select(next:PackKind){
  if(next===kind)return;
  setKind(next);setSize('');setAvailable('');setRate('');
 }
 return <YStack gap="2" borderTopWidth={1} borderColor="border-color" p="2">
  <H4 text="right">عبوات ثابتة القياس</H4>
  <Paragraph text="right">احسب عدد العبوات وسعر كل عبوة من الوزن أو الحجم. لا يشمل الوزن المتغير عند التسليم.</Paragraph>
  <XStack gap="2" flexWrap="wrap">
   <Button flex={1} theme={kind==='mass'?'accent':undefined} disabled={busy} onPress={()=>select('mass')}>وزن ثابت</Button>
   <Button flex={1} theme={kind==='volume'?'accent':undefined} disabled={busy} onPress={()=>select('volume')}>حجم ثابت</Button>
  </XStack>
  <Paragraph text="right">مقدار العبوة ({base})</Paragraph>
  <Input aria-label="مقدار العبوة" value={size} onChangeText={setSize} direction="ltr" text="right" keyboardType="numeric" disabled={busy}/>
  <Paragraph text="right">إجمالي المقدار المتاح ({base})</Paragraph>
  <Input aria-label="إجمالي المقدار المتاح" value={available} onChangeText={setAvailable} direction="ltr" text="right" keyboardType="numeric" disabled={busy}/>
  <Paragraph text="right">السعر لكل {standard} بالوحدة الصغرى ({currency})</Paragraph>
  <Input aria-label="سعر المقدار المرجعي" value={rate} onChangeText={setRate} direction="ltr" text="right" keyboardType="numeric" disabled={busy}/>
  {result.ok?<YStack gap="1">
   <Paragraph fontWeight="700" text="right">{result.pack.unit}</Paragraph>
   <Paragraph text="right">عدد العبوات: {result.pack.stockQty}</Paragraph>
   <Paragraph text="right">سعر العبوة: {result.pack.priceMinor} {currency}</Paragraph>
  </YStack>:touched?<Paragraph role="alert" text="right">{errors[result.reason]}</Paragraph>:null}
  <Button theme="accent" disabled={busy||!result.ok} onPress={()=>{if(result.ok)onApply(result.pack)}}>اعتماد بيانات العبوة</Button>
  <Button disabled={busy} onPress={onClose}>إغلاق حساب العبوات</Button>
 </YStack>;
}
