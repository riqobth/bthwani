import type {HandoverMethod,PublishedStore} from '@bthwani/api-client';
import {Body,Button,Row,Stack} from '@bthwani/ui-expo/components';
import {useState} from 'react';
import {availableHandover,storeFulfillment} from './store-fulfillment';

export function preferredHandover(store:PublishedStore):HandoverMethod{
 const options=storeFulfillment(store);
 return options.delivery&&(options.platformDelivery||options.storeDelivery)?'delivery':options.pickup?'pickup':'delivery';
}

export function StoreFulfillment({store,method,onMethodChange,disabled=false}:{
 store:PublishedStore;method?:HandoverMethod;onMethodChange?:(method:HandoverMethod)=>void;disabled?:boolean;
}){
 const options=storeFulfillment(store);
 const [localMethod,setLocalMethod]=useState<HandoverMethod>(()=>preferredHandover(store));
 const canDeliver=options.delivery&&(options.platformDelivery||options.storeDelivery);
 const selected=availableHandover(store,method??localMethod);
 const change=onMethodChange??setLocalMethod;
 return <Stack gap="sm" testID="store-handover-choice">
  <Row gap="sm" flexWrap="wrap">
   {canDeliver?<Button compact touchTarget selected={selected==='delivery'} disabled={disabled}
    variant={selected==='delivery'?'primary':'secondary'} onPress={()=>change('delivery')}>التوصيل</Button>:null}
   {options.pickup?<Button compact touchTarget selected={selected==='pickup'} disabled={disabled}
    variant={selected==='pickup'?'primary':'secondary'} onPress={()=>change('pickup')}>الاستلام من المتجر</Button>:null}
  </Row>
  {canDeliver||options.pickup?<Stack gap="xs">
   <Body color="muted">{selected==='pickup'?'عنوان الاستلام':'عنوان المتجر'} · {store.address}</Body>
   {selected==='delivery'&&canDeliver?<Body color="muted">يُحدد عنوان التوصيل في الفاتورة</Body>:null}
  </Stack>:<Body color="muted">{options.deliveryReason==='disabled'
   ?'التوصيل والاستلام غير متاحين حاليًا':'لا توجد منطقة توصيل نشطة أو استلام متاح حاليًا'}</Body>}
 </Stack>;
}
