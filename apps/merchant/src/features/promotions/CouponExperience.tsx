import {useState} from 'react';
import {Modal,ScrollView} from 'react-native';
import {formatMoney,parseIntegerInput,type StoreCoupon,type productClient} from '@bthwani/api-client';
import {Body,Button,Field,SectionTitle,Stack} from '@bthwani/ui-expo/components';
import {CouponPreview} from '@bthwani/ui-expo/coupon-preview';
import type {AppliedCouponPreview} from '@bthwani/ui-expo/coupon-preview';

/** Uses the owning domain's read-only validation of an existing coupon. */
export function CouponExperience({client,storeId,coupon,onClose}:{client:ReturnType<typeof productClient>;storeId:number;coupon:StoreCoupon;onClose:()=>void}){
 const [raw,setRaw]=useState('1000');
 const [currency,setCurrency]=useState(coupon.currency??'YER');
 const [applied,setApplied]=useState<AppliedCouponPreview|null>(null);
 const amount=parseIntegerInput(raw,1,Number.MAX_SAFE_INTEGER);
 const validCurrency=/^[A-Z]{3}$/.test(currency);
 return <Modal visible onRequestClose={onClose}>
  <ScrollView contentContainerStyle={{padding:20,gap:16}}>
   <Stack gap="md">
    <SectionTitle>تجربة الكوبون {coupon.code}</SectionTitle>
    <Body color="muted">أدخل إجمالي الأصناف بالوحدة الصغرى. التحقق لا يستخدم الكوبون أو يحجز رصيدًا.</Body>
    <Field aria-label="إجمالي السلة التجريبية" keyboardType="numeric" value={raw}
     onChangeText={v=>{setRaw(v);setApplied(null)}}/>
    <Field aria-label="عملة السلة التجريبية" maxLength={3} value={currency}
     onChangeText={v=>{setCurrency(v.toUpperCase());setApplied(null)}}/>
    {amount!==null&&validCurrency?<CouponPreview key={JSON.stringify([amount,currency])} api={client} storeId={storeId}
     subtotalMinor={amount} currency={currency} initialCode={coupon.code} simulation onApplied={setApplied}/>:null}
    {applied&&validCurrency?<Body>الإجمالي بعد الخصم {formatMoney(applied.finalSubtotalMinor,currency)}</Body>:null}
    <Button onPress={onClose}>إغلاق التجربة</Button>
   </Stack>
  </ScrollView>
 </Modal>;
}
