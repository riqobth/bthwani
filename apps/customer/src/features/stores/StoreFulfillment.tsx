import type {PublishedStore} from '@bthwani/api-client';
import {Body,Stack} from '@bthwani/ui-expo/components';
import {storeFulfillment} from './store-fulfillment';

export function StoreFulfillment({store}:{store:PublishedStore}){
 const options=storeFulfillment(store);
 return <Stack gap="xs" testID="store-fulfillment">
  <Body emphasis="strong">طرق التسليم المهيأة</Body>
  <Body color={options.pickup?'accent':'muted'}>
   {options.pickup?'الاستلام من المتجر مفعّل':'الاستلام من المتجر غير مفعّل'}
  </Body>
  {options.delivery?<>
   <Body color="accent">التوصيل مفعّل للمناطق المحددة</Body>
   <Body color="muted">جهة التوصيل {[
    ...(options.platformDelivery?['كابتن بثواني']:[]),
    ...(options.storeDelivery?['كابتن المتجر']:[]),
   ].join(' أو ')}</Body>
   <Body color="muted">مناطق التوصيل: {store.serviceAreas.map(a=>`${a.cityName} — ${a.serviceAreaName}`).join(' · ')}</Body>
  </>:<Body color="muted">{options.deliveryReason==='disabled'
   ?'التوصيل غير مفعّل في المتجر':'لا توجد مناطق توصيل نشطة لهذا المتجر حاليًا'}</Body>}
 </Stack>;
}
