import * as Location from 'expo-location';
import {useEffect,useRef,useState} from 'react';
import {Body,Button,Stack} from '../../components/primitives';
import {locationCityMismatch,streetSuggestion} from './format';
import {localSimulation} from '../../development/local-simulation';

export function AddressLocation({disabled,expectedCity,onApply}:{disabled:boolean;expectedCity?:string;onApply:(address:string)=>void}){
 const [busy,setBusy]=useState(false);
 const [suggestion,setSuggestion]=useState<{address:string;city:string|null}|null>(null);
 const [message,setMessage]=useState('');
 const active=useRef(true);
 const running=useRef(false);
 useEffect(()=>{active.current=true;return ()=>{active.current=false}},[]);
 async function locate(){
  if(disabled||running.current)return;
  running.current=true;setBusy(true);setSuggestion(null);setMessage('');
  try{
   if(localSimulation){setSuggestion({address:'شارع تجريبي، مبنى ١',city:expectedCity??null});return;}
   const permission=await Location.requestForegroundPermissionsAsync();
   if(!active.current)return;
   if(!permission.granted){setMessage('لم يُسمح باستخدام الموقع. يمكنك إدخال العنوان يدويًا.');return;}
   const point=await Location.getCurrentPositionAsync({accuracy:Location.Accuracy.Balanced});
   if(!active.current)return;
   const rows=await Location.reverseGeocodeAsync(point.coords);
   if(!active.current)return;
   const row=rows.find(row=>streetSuggestion(row)!==null);
   const address=row&&streetSuggestion(row);
   if(address)setSuggestion({address,city:row?.city??null});
   else setMessage('لم يتوفر عنوان شارع واضح. أدخله يدويًا.');
  }catch{if(active.current)setMessage('تعذّر تحديد العنوان. يمكنك إدخاله يدويًا.');}
  finally{running.current=false;if(active.current)setBusy(false);}
 }
 return <Stack gap="xs">
  <Body color="muted">{localSimulation?'يُقترح عنوان تجريبي دون استخدام موقع الجهاز.':'عند الطلب يُستخدم موقعك لدى خدمة خرائط الجهاز لاقتراح عنوان شارع.'}</Body>
  <Button variant="secondary" disabled={disabled||busy} onPress={()=>void locate()}>{localSimulation?'اقتراح عنوان تجريبي':'اقتراح عنوان من موقعي'}</Button>
  {message?<Body role="status">{message}</Body>:null}
  {suggestion?<Stack gap="xs">
   <Body>العنوان المقترح · {suggestion.address}</Body>
   {locationCityMismatch(expectedCity,suggestion.city)?<Body role="alert" color="warning">
    قد يكون موقع الجهاز في {suggestion.city} خارج المدينة المختارة {expectedCity}. تحقّق من عنوان المستلم أو أدخله يدويًا.
   </Body>:null}
   <Button disabled={disabled||busy} onPress={()=>{onApply(suggestion.address);setSuggestion(null)}}>
    {locationCityMismatch(expectedCity,suggestion.city)?'تأكيد استخدام العنوان في المنطقة المختارة':'استخدام العنوان المقترح'}
   </Button>
   <Button variant="ghost" onPress={()=>setSuggestion(null)}>تجاهل الاقتراح</Button>
  </Stack>:null}
 </Stack>;
}
