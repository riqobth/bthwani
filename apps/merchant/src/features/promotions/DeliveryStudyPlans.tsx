import {useCallback,useEffect,useMemo,useState} from 'react';
import {deliveryStudyRequest,type DeliveryStudyPlan,type Session} from '@bthwani/api-client';
import {Banner,Body,Button,SectionTitle,Stack} from '@bthwani/ui-expo/components';

export function MerchantDeliveryStudyPlans({session}:{session:Session}){
 const api=useMemo(()=>deliveryStudyRequest(session,process.env.EXPO_PUBLIC_API_URL),[session]);
 const [plans,setPlans]=useState<DeliveryStudyPlan[]|null>(null),[error,setError]=useState('');
 const load=useCallback(async()=>{setPlans(await api.plans());setError('')},[api]);
 useEffect(()=>{if(!__DEV__)return;void load().catch(()=>setError('تعذر تحميل الباقات التجريبية.'))},[load]);
 return <Stack gap="md">
  <SectionTitle>اشتراكات التوصيل</SectionTitle>
  <Banner tone="info" role="status">{__DEV__?'باقات افتراضية للتجربة المحلية. لا تُفرض رسوم على المتجر.':'اشتراك توصيل العميل غير مفعّل حاليًا.'}</Banner>
  {__DEV__&&error?<Banner tone="warning" role="alert">{error}</Banner>:null}
  {__DEV__?plans?.map(p=><Stack key={p.id} gap="sm" padding="md" radius="control" borderWidth={1} borderColor="border">
   <Body emphasis="strong">{p.name}</Body>
   <Body>{p.price} وحدة تجريبية · {p.days} يومًا</Body>
   <Body color="muted">{p.deliveries} توصيلات · حد الطلب {p.minimum} وحدة</Body>
  </Stack>):null}
  {__DEV__&&plans?.length===0?<Body>لا توجد باقات منشورة.</Body>:null}
  {__DEV__?<Button variant="secondary" onPress={()=>void load().catch(()=>setError('تعذر تحديث الباقات.'))}>تحديث الباقات</Button>:null}
  <Body color="muted">تبقى عروض متجرك وكوبوناته مستقلة عن اشتراك التوصيل.</Body>
 </Stack>;
}
