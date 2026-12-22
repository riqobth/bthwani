import {formatMoney,parseIntegerInput,type SharedCatalogueOfferInput} from '@bthwani/api-client';
import {useState} from 'react';
import {Banner, Button, Card, ItemTitle, Field, Body, Row, Stack} from '@bthwani/ui-expo/components';
import {fixedPack,measurementBase,measurementInput,type FixedPack,type MeasureUnit,type PackKind} from './fixed-pack';

const errors={
 invalid:'أدخل قياسًا دقيقًا حتى أصغر وحدة وسعرًا صحيحًا، دون تقريب.',
 stock_remainder:'الكمية المتاحة لا تنقسم إلى عبوات كاملة. أدخل كمية العبوات المتاحة فقط.',
 price_remainder:'سعر العبوة الناتج ليس عددًا صحيحًا من الوحدة النقدية الصغرى. اختر سعرًا أو حجمًا آخر.',
 range:'الكمية أو السعر الناتج يتجاوز الحدود المدعومة.'
};

export type PackMeasurement=NonNullable<SharedCatalogueOfferInput['measurement']>;
export function FixedPackForm({busy,currency,onApply,onClose}:{busy:boolean;currency:string;onApply:(pack:FixedPack,measurement:PackMeasurement)=>void;onClose:()=>void}){
 const [kind,setKind]=useState<PackKind>('mass');
 const [unit,setUnit]=useState<MeasureUnit>('base');
 const [unitError,setUnitError]=useState(false);
 const [size,setSize]=useState('');
 const [available,setAvailable]=useState('');
 const [rate,setRate]=useState('');
 const result=fixedPack(kind,size,available,rate,unit);
 const base=kind==='mass'?'غ':kind==='volume'?'مل':'مم',standard=kind==='mass'?'كغ':kind==='volume'?'لتر':'متر';
 const measure=unit==='base'?base:standard;
 const touched=!!(size||available||rate);
 function select(next:PackKind){
  if(next===kind)return;
  setKind(next);setUnit('base');setUnitError(false);setSize('');setAvailable('');setRate('');
 }
 function changeUnit(next:MeasureUnit){
  if(next===unit)return;
  const sizeBase=size?measurementBase(size,unit):0,availableBase=available?measurementBase(available,unit):0;
  if(sizeBase===null||availableBase===null){setUnitError(true);return}
  setSize(size?measurementInput(sizeBase,next):'');
  setAvailable(available?measurementInput(availableBase,next):'');
  setUnit(next);setUnitError(false);
 }
 return <Card gap="sm">
  <ItemTitle>عبوات ثابتة القياس</ItemTitle>
  <Body color="muted">احسب عدد العبوات وسعر كل عبوة من الوزن أو الحجم أو الطول. لا يشمل القياس المتغير عند التسليم.</Body>
  <Row gap="sm" flexWrap="wrap">
   <Button flex={1} selected={kind==='mass'} variant={kind==='mass'?'primary':undefined} disabled={busy} onPress={()=>select('mass')}>وزن ثابت</Button>
   <Button flex={1} selected={kind==='volume'} variant={kind==='volume'?'primary':undefined} disabled={busy} onPress={()=>select('volume')}>حجم ثابت</Button>
   <Button flex={1} selected={kind==='length'} variant={kind==='length'?'primary':undefined} disabled={busy} onPress={()=>select('length')}>طول ثابت</Button>
  </Row>
  <Row gap="sm" flexWrap="wrap">
   <Button selected={unit==='base'} variant={unit==='base'?'primary':undefined} disabled={busy} onPress={()=>changeUnit('base')}>{base}</Button>
   <Button selected={unit==='standard'} variant={unit==='standard'?'primary':undefined} disabled={busy} onPress={()=>changeUnit('standard')}>{standard}</Button>
  </Row>
  {unitError?<Banner tone="warning" role="alert">صحّح القياسات المدخلة قبل تغيير الوحدة.</Banner>:null}
  <Body>مقدار العبوة ({measure})</Body>
  <Field aria-label="مقدار العبوة" value={size} onChangeText={v=>{setSize(v);setUnitError(false)}} keyboardType={unit==='base'?'numeric':'decimal-pad'} disabled={busy}/>
  <Body>إجمالي المقدار المتاح ({measure})</Body>
  <Field aria-label="إجمالي المقدار المتاح" value={available} onChangeText={v=>{setAvailable(v);setUnitError(false)}} keyboardType={unit==='base'?'numeric':'decimal-pad'} disabled={busy}/>
  <Body>السعر لكل {standard} بالوحدة الصغرى ({currency})</Body>
  <Field aria-label="سعر المقدار المرجعي" value={rate} onChangeText={setRate} keyboardType="numeric" disabled={busy}/>
  {result.ok?<Stack gap="xs">
   <Body emphasis="strong">{result.pack.unit}</Body>
   <Body>عدد العبوات: {result.pack.stockQty}</Body>
   <Body>سعر العبوة: {formatMoney(result.pack.priceMinor,currency)}</Body>
  </Stack>:touched?<Banner tone="warning" role="alert">{errors[result.reason]}</Banner>:null}
  <Button variant="primary" disabled={busy||!result.ok} onPress={()=>{
   const baseAmount=measurementBase(size,unit),availableBase=measurementBase(available,unit),rateMinor=parseIntegerInput(rate,0,Number.MAX_SAFE_INTEGER);
   if(result.ok&&baseAmount!==null&&availableBase!==null&&rateMinor!==null)onApply(result.pack,{kind,baseAmount,availableBase,rateMinor});
  }}>اعتماد بيانات العبوة</Button>
  <Button disabled={busy} onPress={onClose}>إغلاق حساب العبوات</Button>
 </Card>;
}
