import {formatMoney,type StoreCoupon} from '@bthwani/api-client';

export function discountLabel(coupon:StoreCoupon){
 if(coupon.discountType==='percent_bps'){
  const pct=coupon.discountValue/100;
  return `${pct.toFixed(coupon.discountValue%100===0?0:2)}%`;
 }
 return formatMoney(coupon.discountValue,coupon.currency??'YER');
}

export function couponLimitLabel(value:number,currency:string|null|undefined,limit:number|null|undefined,used=0){
 if(!currency||limit==null)return 'لا يوجد سقف إجمالي ثابت للخصم. راجع الشروط قبل التأكيد.';
 const remaining=Math.max(0,limit-used);
 return 'أقصى خصم للاستخدامات المتبقية للكوبون '+formatMoney(BigInt(value)*BigInt(remaining),currency);
}
