import {Body,Button,Stack} from '@bthwani/ui/components';
import {localSimulation} from '@bthwani/ui/local-simulation';
import {publicLinkOrigin} from '@bthwani/ui/store-link';
import {useDesignTheme} from '@bthwani/ui/theme';
import {useState} from 'react';
import {Platform,Share,Text} from 'react-native';
import {draftQuantity,type StoreCarts} from './cart';
import {encodeSharedList} from './shared-list-code';

export function ShoppingListShare({carts,disabled}:{carts:StoreCarts;disabled:boolean}){
 const theme=useDesignTheme();
 const [result,setResult]=useState<{link:string;status:'copied'|'manual'}>();
 const lines=Object.entries(carts).flatMap(([store,cart])=>Object.values(cart).map(line=>({
  storeId:Number(store),itemId:line.itemId,quantity:draftQuantity(line)??0
 })));
 const encoded=encodeSharedList(lines);
 const origin=publicLinkOrigin(Platform.OS==='web'&&typeof window!=='undefined'?window.location.origin:process.env.EXPO_PUBLIC_CUSTOMER_ORIGIN);
 const link=encoded&&origin?`${origin}/?sharedList=${encoded}`:undefined;
 const status=result?.link===link?result?.status:undefined;
 async function share(){
  if(!link)return;
  setResult(undefined);
  try{
   if(localSimulation)setResult({link,status:'manual'});
   else if(Platform.OS!=='web')await Share.share({message:link});
   else if(typeof navigator!=='undefined'&&navigator.share)await navigator.share({url:link});
   else if(typeof navigator!=='undefined'&&navigator.clipboard){await navigator.clipboard.writeText(link);setResult({link,status:'copied'})}
   else setResult({link,status:'manual'});
  }catch(error){if(!(error instanceof Error&&error.name==='AbortError'))setResult({link,status:'manual'})}
 }
 if(!lines.length)return null;
 return <Stack gap="xs">
  <Button variant="secondary" disabled={disabled||!link} onPress={()=>void share()}>{localSimulation?'عرض رابط قائمة المنتجات':'مشاركة قائمة المنتجات'}</Button>
  <Body color="muted">يتضمن الرابط المنتجات والكميات فقط. يراجع المستلم العروض والأسعار الحالية قبل الإضافة.</Body>
  {!link?<Body role="status" color="warning">{encoded?'رابط تطبيق العميل غير متاح حاليًا.':
   'تعذّر إنشاء رابط لهذه السلة. شارك حتى 50 صنفًا من 10 متاجر.'}</Body>:null}
  {status==='copied'?<Body role="status">تم نسخ رابط القائمة.</Body>:null}
  {status==='manual'&&link?<><Body role="status">حدد الرابط لنسخه يدويًا.</Body><Text selectable style={{color:theme.text}}>{link}</Text></>:null}
 </Stack>;
}
