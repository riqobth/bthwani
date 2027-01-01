import {useState} from 'react';
import {Platform,Share,Text} from 'react-native';
import Feather from '@expo/vector-icons/Feather';
import {Body,BrandIconAction,Button,Stack} from '../components/primitives';
import {useDesignTheme} from '../theme/provider';
import {storeLink} from './store-link';
import {QR} from '../components/QR';
import {localSimulation} from '../development/local-simulation';

export function StoreShare({storeId,itemId,campaignId,merchant=false,iconOnly=false,circular=false,statusColor}:{storeId:number;itemId?:number;campaignId?:number;merchant?:boolean;iconOnly?:boolean;circular?:boolean;statusColor?:string}){
 const theme=useDesignTheme();
 const [status,setStatus]=useState<'copied'|'manual'>();
 const web=Platform.OS==='web';
 const url=storeLink(web&&!merchant&&typeof window!=='undefined'?window.location.origin:process.env.EXPO_PUBLIC_CUSTOMER_ORIGIN,storeId,itemId,campaignId);
 if(!url)return merchant?<Body role="alert">رابط تطبيق العميل غير متاح حاليًا.</Body>:null;
 const link=url;
 async function share(){
  setStatus(undefined);
  if(localSimulation){setStatus('manual');return;}
  try{
   if(!web)await Share.share({message:link});
   else if(navigator.share)await navigator.share({url:link});
   else{await navigator.clipboard.writeText(link);setStatus('copied')}
  }catch(error){
   if(!(error instanceof Error&&error.name==='AbortError'))setStatus('manual');
  }
 }
 return <Stack gap="sm" alignItems={merchant?'center':undefined}>
  {merchant?<QR payload={link}/>:null}
  {merchant||status==='manual'?<Text selectable style={{color:statusColor??(iconOnly?theme.onBrand:theme.text)}}>{link}</Text>:null}
  {iconOnly?<BrandIconAction circular={circular} surfaceColor={circular?'rgba(255,255,255,0.18)':undefined} label={localSimulation?'عرض رابط المتجر':'مشاركة المتجر'} icon={<Feather name="upload" size={circular?19:21} color={circular?'#FFFFFF':theme.onBrand}/>} onPress={()=>void share()}/>:<Button compact variant="secondary" onPress={()=>void share()}>
   {(localSimulation?'عرض رابط ':web&&typeof navigator!=='undefined'&&!navigator.share?'نسخ رابط ':'مشاركة ')+(campaignId?'الحملة':itemId?'المنتج':'المتجر')}
  </Button>}
  {status?(statusColor?<Text role="status" accessibilityLiveRegion="polite" style={{color:statusColor}}>{status==='copied'?'تم نسخ الرابط':'يمكنك تحديد الرابط ونسخه يدويًا.'}</Text>:<Body role="status" color={iconOnly?'onBrand':undefined}>{status==='copied'?'تم نسخ الرابط':'يمكنك تحديد الرابط ونسخه يدويًا.'}</Body>):null}
 </Stack>;
}
