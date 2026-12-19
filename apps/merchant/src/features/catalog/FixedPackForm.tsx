import {formatMoney} from '@bthwani/api-client';
import {useState} from 'react';
import {Button, ItemTitle, Field, Body, Row, Stack} from '@bthwani/ui-expo/components';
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
 return <Stack gap="sm" borderTopWidth={1} borderColor="border" padding="sm">
  <ItemTitle>عبوات ثابتة القياس</ItemTitle>
  <Body>احسب عدد العبوات وسعر كل عبوة من الوزن أو الحجم. لا يشمل الوزن المتغير عند التسليم.</Body>
  <Row gap="sm" flexWrap="wrap">
   <Button flex={1} selected={kind==='mass'} variant={kind==='mass'?'primary':undefined} disabled={busy} onPress={()=>select('mass')}>وزن ثابت</Button>
   <Button flex={1} selected={kind==='volume'} variant={kind==='volume'?'primary':undefined} disabled={busy} onPress={()=>select('volume')}>حجم ثابت</Button>
  </Row>
  <Body>مقدار العبوة ({base})</Body>
  <Field aria-label="مقدار العبوة" value={size} onChangeText={setSize} keyboardType="numeric" disabled={busy}/>
  <Body>إجمالي المقدار المتاح ({base})</Body>
  <Field aria-label="إجمالي المقدار المتاح" value={available} onChangeText={setAvailable} keyboardType="numeric" disabled={busy}/>
  <Body>السعر لكل {standard} بالوحدة الصغرى ({currency})</Body>
  <Field aria-label="سعر المقدار المرجعي" value={rate} onChangeText={setRate} keyboardType="numeric" disabled={busy}/>
  {result.ok?<Stack gap="xs">
   <Body emphasis="strong">{result.pack.unit}</Body>
   <Body>عدد العبوات: {result.pack.stockQty}</Body>
   <Body>سعر العبوة: {formatMoney(result.pack.priceMinor,currency)}</Body>
  </Stack>:touched?<Body role="alert">{errors[result.reason]}</Body>:null}
  <Button variant="primary" disabled={busy||!result.ok} onPress={()=>{if(result.ok)onApply(result.pack)}}>اعتماد بيانات العبوة</Button>
  <Button disabled={busy} onPress={onClose}>إغلاق حساب العبوات</Button>
 </Stack>;
}
