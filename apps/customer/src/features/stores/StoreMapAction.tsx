import {useState} from 'react';
import {Linking} from 'react-native';
import type {PublishedStore} from '@bthwani/api-client';
import {Body,Button,Row,Stack} from '@bthwani/ui-expo/components';
import {storeMapUrl} from './store-map';

function MapConfirmation({url,hasPoint,preview}:{url:string;hasPoint:boolean;preview:boolean}){
 const [confirming,setConfirming]=useState(false);
 const [failed,setFailed]=useState(false);
 function open(){
  if(!confirming||preview)return;
  setConfirming(false);setFailed(false);
  void Linking.openURL(url).catch(()=>setFailed(true));
 }
 return <Stack gap="xs">
  {confirming?<>
   <Body color="muted">{hasPoint?'ستُرسل إحداثيات المتجر المنشورة إلى خرائط Google.':'سيُرسل عنوان المتجر ومدينته إلى خرائط Google للبحث عنه.'}</Body>
   <Row gap="sm" flexWrap="wrap">
    <Button compact onPress={open}>المتابعة إلى خرائط Google</Button>
    <Button compact variant="ghost" onPress={()=>setConfirming(false)}>إلغاء</Button>
   </Row>
  </>:<Button compact variant="secondary" disabled={preview} onPress={()=>{setFailed(false);setConfirming(true)}}>
   {hasPoint?'فتح الخريطة':'البحث عن عنوان المتجر في الخريطة'}
  </Button>}
  {failed?<Body role="status" color="warning">تعذّر فتح الخرائط. يمكنك استخدام عنوان المتجر الظاهر أعلاه.</Body>:null}
 </Stack>;
}

export function StoreMapAction({store,preview=false}:{store:PublishedStore;preview?:boolean}){
 const url=storeMapUrl(store);
 return <MapConfirmation key={url} url={url} hasPoint={!!store.discoveryLocation} preview={preview}/>;
}
