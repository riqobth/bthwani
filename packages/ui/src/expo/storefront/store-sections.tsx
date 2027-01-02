import {useState,type ReactNode} from 'react';
import {defaultStoreAppearance,formatMoney,storeSections,type StoreAppearance,type StoreSection,type StoreCoupon} from '@bthwani/api-client';
import {Body,Button,ItemTitle,SectionTitle,Stack} from '../components/primitives';
import Feather from '@expo/vector-icons/Feather';
import {useDesignTheme} from '../theme/provider';

/** Only optional sections are reorderable. Catalog, warnings and cart remain fixed. */
export function StoreSections({appearance,content}:{appearance?:StoreAppearance;content:Partial<Record<StoreSection,ReactNode>>}){
 const order=storeSections(appearance??defaultStoreAppearance);
 return <>{order.map(section=>content[section]?<StoreSectionSlot key={section}>{content[section]}</StoreSectionSlot>:null)}</>;
}
function StoreSectionSlot({children}:{children:ReactNode}){return <>{children}</>}
export function StoreCampaignSurface({title,storeName,children}:{title:string;storeName:string;children:ReactNode}){
 const theme=useDesignTheme();
 return <Stack background="tint" radius="card" padding="md" gap="sm">
  <Stack flexDirection="row" alignItems="center" gap="sm">
   <Feather name="tag" size={22} color={theme.accent}/>
   <Stack flex={1} gap="xs"><Body emphasis="strong">{title}</Body><Body color="muted">{storeName}</Body></Stack>
  </Stack>
  {children}
 </Stack>;
}
export function StoreCampaignTerms({coupon,itemNames={}}:{coupon:Pick<StoreCoupon,'code'|'discountType'|'discountValue'|'currency'|'minSubtotalMinor'|'firstOrderOnly'|'quantityOffer'>&{fundingSource?:'merchant'|'platform';handoverScope?:'pickup'};itemNames?:Record<number,string>}){
 const names=(ids:number[])=>ids.map(id=>itemNames[id]??`صنف #${id}`).join('، ');
 return <Stack gap="xs">
  <Body>رمز الكوبون {coupon.code}</Body>
  {coupon.firstOrderOnly?<Body color="muted">{coupon.fundingSource==='platform'?'لأول طلب من المنصة فقط':'لأول طلب من المتجر فقط'} · تتحقق الأهلية عند مراجعة السلة.</Body>:null}
  {coupon.handoverScope==='pickup'?<Body color="muted">متاح للاستلام والدفع بالمحفظة ضمن العرض التجريبي.</Body>:null}
  <Body>{coupon.discountType!=='fixed_minor'?`خصم ${coupon.discountValue/100}٪`:
   coupon.currency?`خصم ${formatMoney(coupon.discountValue,coupon.currency)}`:'قيمة الخصم غير متاحة'}</Body>
  {coupon.quantityOffer?<>
   <Body>شراء {coupon.quantityOffer.buyQuantity} وحدة مؤهلة يمنح خصمًا على {coupon.quantityOffer.rewardQuantity} وحدة مكافأة.</Body>
   <Body color="muted">أصناف الشراء · {names(coupon.quantityOffer.qualifyingItemIds)}</Body>
   <Body color="muted">أصناف المكافأة · {names(coupon.quantityOffer.rewardItemIds)}</Body>
  </>:null}
  {coupon.minSubtotalMinor>0?<Body color="muted">الحد الأدنى للسلة {coupon.currency?
   formatMoney(coupon.minSubtotalMinor,coupon.currency):`${coupon.minSubtotalMinor} وحدة نقدية صغرى من عملة الطلب`}</Body>:null}
  <Body color="muted">يتحقق الخصم النهائي عند مراجعة السلة وفق شروط الكوبون.</Body>
 </Stack>;
}
export function StoreBundleSurface({name,children}:{name:string;children:ReactNode}){
 return <Stack gap="xs" padding="sm" radius="card" background="surface"><ItemTitle>{name}</ItemTitle>{children}</Stack>;
}
/** Synthetic content uses the same surfaces without accessing live data. */
export function StoreSectionSample({section,onAddBundle,sampleTitle}:{section:StoreSection;onAddBundle?:()=>void;sampleTitle?:string}){
 const [expanded,setExpanded]=useState(false);
 return section==='campaigns'?<Stack gap="sm">
  <SectionTitle>العروض المروّجة</SectionTitle>
  <StoreCampaignSurface title="عرض تجريبي" storeName="المتجر التجريبي">
   <Button compact variant="tonal" expanded={expanded} onPress={()=>setExpanded(v=>!v)}>{expanded?'إغلاق تفاصيل العرض':'تفاصيل العرض'}</Button>
   {expanded?<Body>خصم تجريبي على السلة</Body>:null}
  </StoreCampaignSurface>
 </Stack>:<Stack gap="sm">
  <ItemTitle>حزم المتجر</ItemTitle>
  <StoreBundleSurface name="حزمة تجريبية"><Body>{sampleTitle??'منتج تجريبي'} × 1</Body>
   <Button onPress={()=>onAddBundle?.()} disabled={!onAddBundle}>إضافة حزمة تجريبية</Button>
  </StoreBundleSurface>
 </Stack>;
}
