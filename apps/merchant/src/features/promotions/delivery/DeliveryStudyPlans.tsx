import {useCallback,useEffect,useState} from 'react';
import {formatMoney,type DeliveryStudyOffer,type ProductClient,type Session} from '@bthwani/api-client';
import {Banner,Body,Button,SectionTitle,Stack} from '@bthwani/ui/components';

export function MerchantDeliveryStudyPlans({client,session,storeId}:{client:ProductClient;session:Session;storeId:number}){
 const [plans,setPlans]=useState<DeliveryStudyOffer[]|null>(null),[error,setError]=useState('');
 const load=useCallback(async()=>{setPlans(await client.deliveryStudyPlans(session));setError('')},[client,session]);
 useEffect(()=>{if(!__DEV__)return;void load().catch(()=>setError('تعذر تحميل الباقات التجريبية.'))},[load]);
 return <Stack gap="md">
  <SectionTitle>اشتراكات التوصيل</SectionTitle>
  <Banner tone="info" role="status">{__DEV__?'باقات افتراضية للتجربة المحلية. لا تُفرض رسوم على المتجر.':'اشتراك توصيل العميل غير مفعّل حاليًا.'}</Banner>
  {__DEV__&&error?<Banner tone="warning" role="alert">{error}</Banner>:null}
  {__DEV__?plans?.filter(p=>p.storeIds.includes(String(storeId))).map(p=><Stack key={p.id} gap="sm" padding="md" radius="control" borderWidth={1} borderColor="border">
   <Body emphasis="strong">{p.name}</Body>
   <Body>{formatMoney(p.price,p.currency)} تجريبي · {p.days} يومًا</Body>
   <Body color="muted">{p.deliveries} توصيلات · حد الطلب {formatMoney(p.minimum,p.currency)}</Body>
  </Stack>):null}
  {__DEV__&&plans?.length===0?<Body>لا توجد باقات منشورة.</Body>:null}
  {__DEV__?<Button variant="secondary" onPress={()=>void load().catch(()=>setError('تعذر تحديث الباقات.'))}>تحديث الباقات</Button>:null}
  <Body color="muted">تبقى عروض متجرك وكوبوناته مستقلة عن اشتراك التوصيل.</Body>
 </Stack>;
}
