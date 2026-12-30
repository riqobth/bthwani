import {useRef,useState} from 'react';
import {Modal,ScrollView} from 'react-native';
import {formatMoney,moneyInputText,parseMoneyInput,type CouponValidationResult,type CreateStoreCouponInput,type Session,type productClient} from '@bthwani/api-client';
import {Banner,Body,Button,Field,SectionTitle,Stack} from '@bthwani/ui/components';

/** Read-only evaluation of the current form. No coupon is created or redeemed. */
export function DraftCouponExperience({client,session,storeId,coupon,onClose}:{client:ReturnType<typeof productClient>;session:Session;storeId:number;coupon:CreateStoreCouponInput;onClose:()=>void}){
 const [currency,setCurrency]=useState(coupon.currency??'YER');
 const [raw,setRaw]=useState(()=>moneyInputText(1000,coupon.currency??'YER')??'');
 const [result,setResult]=useState<CouponValidationResult|null>(null);
 const [busy,setBusy]=useState(false);
 const [error,setError]=useState(false);
 const generation=useRef(0);
 const parsed=parseMoneyInput(raw,currency);
 const amount=parsed!==null&&parsed>0?parsed:null;
 const validCurrency=/^[A-Z]{3}$/.test(currency);
 function reset(){generation.current++;setResult(null);setError(false);setBusy(false)}
 async function evaluate(){
  if(amount===null||!validCurrency||busy)return;
  const n=++generation.current;setBusy(true);setResult(null);setError(false);
  try{const value=await client.previewStoreCoupon(session,storeId,coupon,amount,currency);if(n===generation.current)setResult(value)}
  catch{if(n===generation.current)setError(true)}
  finally{if(n===generation.current)setBusy(false)}
 }
 return <Modal visible onRequestClose={()=>{reset();onClose()}}>
  <ScrollView contentContainerStyle={{padding:20,gap:16}}><Stack gap="md">
   <SectionTitle>معاينة أثر الكوبون {coupon.code}</SectionTitle>
   <Body color="muted">سلة اصطناعية لكوبون مسودة واحد ممول من المتجر. لا يُحفظ الكوبون ولا يُستهلك استخدام.</Body>
   {coupon.firstOrderOnly?<Body>لأول طلب من المتجر فقط. تتحقق الأهلية عند مراجعة العميل.</Body>:null}
   <Field label={`إجمالي السلة التجريبية · ${currency}`} aria-label="إجمالي السلة التجريبية" keyboardType="decimal-pad" value={raw} onChangeText={v=>{reset();setRaw(v)}}/>
   <Field aria-label="عملة السلة التجريبية" maxLength={3} value={currency} onChangeText={v=>{reset();setCurrency(v.toUpperCase())}}/>
   <Button disabled={busy||amount===null||!validCurrency} onPress={()=>void evaluate()}>{busy?'جارٍ التحقق…':'تقييم أثر الخصم'}</Button>
   {error?<Banner tone="warning" role="alert">تعذّر تقييم المسودة. راجع بيانات الكوبون أو حدّث القائمة.</Banner>:null}
   {result?<Banner tone={result.valid?'success':'warning'} role="status">
    {result.valid?`تمويل المتجر · الخصم ${formatMoney(result.discountMinor,currency)} · الإجمالي ${formatMoney(result.finalSubtotalMinor,currency)}`:
     `الخصم غير متاح لهذه السلة · ${reasonLabel(result.reason)}`}
   </Banner>:null}
   <Button variant="secondary" onPress={()=>{reset();onClose()}}>إغلاق المعاينة</Button>
  </Stack></ScrollView>
 </Modal>;
}
function reasonLabel(reason:string|null|undefined){
 switch(reason){
  case 'inactive':return 'الكوبون متوقف';
  case 'not_started':return 'لم يبدأ وقت العرض';
  case 'expired':return 'انتهت صلاحية العرض';
  case 'limit_reached':return 'بلغ العرض حد الاستخدام';
  case 'currency_mismatch':return 'العملة غير مطابقة';
  case 'min_subtotal_not_met':return 'الحد الأدنى للسلة غير متحقق';
  case 'store_unavailable':return 'المتجر غير متاح';
  default:return 'شروط العرض غير متحققة';
 }
}
