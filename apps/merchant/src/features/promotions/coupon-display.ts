import {formatMoney,type StoreCoupon} from '@bthwani/api-client';

export function discountLabel(coupon:StoreCoupon){
 if(coupon.discountType==='percent_bps'){
  const pct=coupon.discountValue/100;
  return `${pct.toFixed(coupon.discountValue%100===0?0:2)}%`;
 }
 return formatMoney(coupon.discountValue,coupon.currency??'YER');
}
