import {useState} from 'react';
import {Modal,ScrollView} from 'react-native';
import {formatMoney,parseIntegerInput,type StoreCoupon,type productClient} from '@bthwani/api-client';
import {Body,Button,Field,SectionTitle,Stack} from '@bthwani/ui/components';
import {CouponPreview} from '@bthwani/ui/coupon-preview';
import type {AppliedCouponPreview} from '@bthwani/ui/coupon-preview';

/** Uses the owning domain's read-only validation of an existing coupon. */
export function CouponExperience({client,storeId,coupon,onClose}:{client:ReturnType<typeof productClient>;storeId:number;coupon:StoreCoupon;onClose:()=>void}){
 const [raw,setRaw]=useState('1000');
 const [currency,setCurrency]=useState(coupon.currency??'YER');
 const [applied,setApplied]=useState<AppliedCouponPreview|null>(null);
 const amount=parseIntegerInput(raw,1,Number.MAX_SAFE_INTEGER);
 const validCurrency=/^[A-Z]{3}$/.test(currency);
 const restricted=coupon.firstOrderOnly||coupon.customerBound||coupon.discountType==='buy_x_get_y';
 return <Modal visible onRequestClose={onClose}>
  <ScrollView contentContainerStyle={{padding:20,gap:16}}>
   <Stack gap="md">
    <SectionTitle>تجربة الكوبون {coupon.code}</SectionTitle>
    <Body color="muted">أدخل إجمالي الأصناف بالوحدة الصغرى. التحقق لا يستخدم الكوبون أو يحجز رصيدًا.</Body>
    {coupon.firstOrderOnly?<Body>{coupon.fundingSource==='platform'?'لأول طلب من المنصة فقط.':'لأول طلب من المتجر فقط.'} تتحقق الأهلية للعميل عند التأكيد.</Body>:null}
    {coupon.customerBound?<Body>مخصص للعميل المرتبط بالقسيمة. يتحقق النظام من حسابه عند المراجعة.</Body>:null}
    {coupon.quantityOffer?<Body>شراء {coupon.quantityOffer.buyQuantity} وحدة مؤهلة يمنح خصمًا على {coupon.quantityOffer.rewardQuantity} وحدة مكافأة.</Body>:null}
    {restricted?<Body>{coupon.discountType!=='fixed_minor'?
      `الخصم ${coupon.discountValue/100}٪`:coupon.currency?
      `الخصم ${formatMoney(coupon.discountValue,coupon.currency)}`:'قيمة الخصم غير متاحة'}</Body>:<>
    <Field aria-label="إجمالي السلة التجريبية" keyboardType="numeric" value={raw}
     onChangeText={v=>{setRaw(v);setApplied(null)}}/>
    <Field aria-label="عملة السلة التجريبية" maxLength={3} value={currency}
     onChangeText={v=>{setCurrency(v.toUpperCase());setApplied(null)}}/>
    {amount!==null&&validCurrency&&!coupon.firstOrderOnly?<CouponPreview key={JSON.stringify([amount,currency])} api={client} storeId={storeId}
     subtotalMinor={amount} currency={currency} initialCode={coupon.code} simulation onApplied={setApplied}/>:null}
    {applied&&validCurrency?<Body>الإجمالي بعد الخصم {formatMoney(applied.finalSubtotalMinor,currency)}</Body>:null}
    </>}
    <Button onPress={onClose}>إغلاق التجربة</Button>
   </Stack>
  </ScrollView>
 </Modal>;
}
