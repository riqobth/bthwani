import type {HandoverMethod,PublishedStore} from '@bthwani/api-client';
import {Body,Button,Row,Stack} from './components';
import {useState,type ReactNode} from 'react';
import {availableHandover,storeFulfillment} from '@bthwani/api-client';

export function preferredHandover(store:PublishedStore):HandoverMethod{
 const options=storeFulfillment(store);
 return options.delivery&&(options.platformDelivery||options.storeDelivery)?'delivery':options.pickup?'pickup':'delivery';
}

export function StoreFulfillment({store,method,onMethodChange,disabled=false,compact=false,mapAction}:{
 store:PublishedStore;method?:HandoverMethod;onMethodChange?:(method:HandoverMethod)=>void;disabled?:boolean;compact?:boolean;mapAction?:ReactNode;
}){
 const options=storeFulfillment(store);
 const [localMethod,setLocalMethod]=useState<HandoverMethod>(()=>preferredHandover(store));
 const canDeliver=options.delivery&&(options.platformDelivery||options.storeDelivery);
 const selected=availableHandover(store,method??localMethod);
 const change=onMethodChange??setLocalMethod;
 return <Stack gap="sm" testID="store-handover-choice">
  <Row gap="sm" flexWrap="wrap">
   {canDeliver?<Button flex={compact?1:undefined} compact touchTarget selected={selected==='delivery'} disabled={disabled}
    variant={selected==='delivery'?'primary':'secondary'} onPress={()=>change('delivery')}>التوصيل</Button>:null}
   {options.pickup?<Button flex={compact?1:undefined} compact touchTarget selected={selected==='pickup'} disabled={disabled}
    variant={selected==='pickup'?'primary':'secondary'} onPress={()=>change('pickup')}>الاستلام من المتجر</Button>:null}
  </Row>
  {canDeliver||options.pickup?<Row gap="sm" alignItems="center" flexWrap="wrap">
   <Stack flex={compact?1:undefined} gap="xs">
   <Body color="muted">{selected==='pickup'?'عنوان الاستلام':'عنوان المتجر'} · {store.address}</Body>
   {selected==='delivery'&&canDeliver?<Body color="muted">يُحدد عنوان التوصيل في الفاتورة</Body>:null}
   </Stack>{mapAction}
  </Row>:<Row alignItems="center" gap="sm" flexWrap="wrap"><Body color="muted">{options.deliveryReason==='disabled'
   ?'التوصيل والاستلام غير متاحين حاليًا':'لا توجد منطقة توصيل نشطة أو استلام متاح حاليًا'}</Body>{mapAction}</Row>}
 </Stack>;
}
