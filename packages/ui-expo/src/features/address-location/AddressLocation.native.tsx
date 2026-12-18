import * as Location from 'expo-location';
import {useEffect,useRef,useState} from 'react';
import {Body,Button,Stack} from '../../components';
import {streetSuggestion} from './format';

export function AddressLocation({disabled,onApply}:{disabled:boolean;onApply:(address:string)=>void}){
 const [busy,setBusy]=useState(false);
 const [suggestion,setSuggestion]=useState<string|null>(null);
 const [message,setMessage]=useState('');
 const active=useRef(true);
 const running=useRef(false);
 useEffect(()=>{active.current=true;return ()=>{active.current=false}},[]);
 async function locate(){
  if(disabled||running.current)return;
  running.current=true;setBusy(true);setSuggestion(null);setMessage('');
  try{
   const permission=await Location.requestForegroundPermissionsAsync();
   if(!active.current)return;
   if(!permission.granted){setMessage('لم يُسمح باستخدام الموقع. يمكنك إدخال العنوان يدويًا.');return;}
   const point=await Location.getCurrentPositionAsync({accuracy:Location.Accuracy.Balanced});
   if(!active.current)return;
   const rows=await Location.reverseGeocodeAsync(point.coords);
   if(!active.current)return;
   const address=rows.map(streetSuggestion).find(Boolean)??null;
   if(address)setSuggestion(address);
   else setMessage('لم يتوفر عنوان شارع واضح. أدخله يدويًا.');
  }catch{if(active.current)setMessage('تعذّر تحديد العنوان. يمكنك إدخاله يدويًا.');}
  finally{running.current=false;if(active.current)setBusy(false);}
 }
 return <Stack gap="xs">
  <Body align="right" color="muted">عند الطلب يُستخدم موقعك لدى خدمة خرائط الجهاز لاقتراح عنوان شارع.</Body>
  <Button variant="secondary" disabled={disabled||busy} onPress={()=>void locate()}>اقتراح عنوان من موقعي</Button>
  {message?<Body align="right" role="status">{message}</Body>:null}
  {suggestion?<Stack gap="xs">
   <Body align="right">العنوان المقترح · {suggestion}</Body>
   <Button disabled={disabled||busy} onPress={()=>{onApply(suggestion);setSuggestion(null)}}>استخدام العنوان المقترح</Button>
   <Button variant="ghost" onPress={()=>setSuggestion(null)}>تجاهل الاقتراح</Button>
  </Stack>:null}
 </Stack>;
}
