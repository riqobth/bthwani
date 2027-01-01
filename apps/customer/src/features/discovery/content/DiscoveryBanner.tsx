import {Body,Button,ItemTitle,Row,Stack} from '@bthwani/ui/components';
import type {PreviewBanner} from '@bthwani/ui/shared/appearance-preview';
import {useEffect,useState} from 'react';
import {router} from 'expo-router';
import {Modal,Platform,Pressable,View} from 'react-native';
import {Image} from 'expo-image';
import {useDesignTheme} from '@bthwani/ui/theme';

export function DiscoveryBanner({banner,onOpen,imageUri,imageAlt}:{banner:PreviewBanner;onOpen:()=>void;imageUri?:string;imageAlt?:string}){
  const theme=useDesignTheme();
  const bg=banner.tone==='highlight'?'highlight':banner.tone==='success'?'successSurface':banner.tone==='info'?'infoSurface':'tint';
  const fg=banner.tone==='highlight'?'onHighlight':banner.tone==='success'?'success':banner.tone==='info'?'info':'accent';
  const [openUri,setOpenUri]=useState<string>();
  const enlarged=!!imageUri&&openUri===imageUri;
  const [failedUri,setFailedUri]=useState<string>();
  const failed=!!imageUri&&failedUri===imageUri;
  useEffect(()=>{
    if(!enlarged||Platform.OS!=='web')return;
    const close=(event:KeyboardEvent)=>{if(event.key==='Escape')setOpenUri(undefined);};
    window.addEventListener('keydown',close);
    return()=>window.removeEventListener('keydown',close);
  },[enlarged]);
  const hasImage=!!imageUri&&!failed;
  return <View style={{backgroundColor:theme[bg],borderWidth:1,borderColor:theme.border,borderRadius:16,overflow:'hidden'}}>
   {hasImage?<Pressable accessibilityRole="button" accessibilityLabel={`تكبير صورة اللافتة: ${imageAlt||banner.title}`}
     onPress={()=>setOpenUri(imageUri)}>
     <Image source={{uri:imageUri}} accessibilityLabel={imageAlt||banner.title} onError={()=>setFailedUri(imageUri)}
       contentFit="cover" cachePolicy="none" style={{width:'100%',aspectRatio:2.35}}/>
   </Pressable>:null}
   <View style={{paddingHorizontal:12,paddingVertical:hasImage?8:14}}>
   <Row alignItems="center" justifyContent="space-between" gap="sm" flexWrap="wrap">
    {banner.destination.kind!=='none'?<Pressable accessibilityRole="link" accessibilityLabel={`فتح وجهة اللافتة: ${banner.title}`} onPress={onOpen} style={{flex:1}}>
     <Stack gap="xxs">
      <ItemTitle color={fg}>{banner.title}</ItemTitle>
      {!hasImage&&banner.subtitle?<Body color={fg}>{banner.subtitle}</Body>:null}
     </Stack>
    </Pressable>:<Stack flex={1} gap="xxs">
     <ItemTitle color={fg}>{banner.title}</ItemTitle>
     {!hasImage&&banner.subtitle?<Body color={fg}>{banner.subtitle}</Body>:null}
    </Stack>}
    {banner.destination.kind!=='none'?<Button compact variant={banner.tone==='highlight'?'primary':'tonal'} onPress={onOpen}>
     {banner.ctaLabel||'عرض المزيد'}
    </Button>:null}
   </Row>
   </View>
   {hasImage?<Modal visible={enlarged} transparent animationType="fade" onRequestClose={()=>setOpenUri(undefined)}>
    <View accessibilityViewIsModal style={{flex:1,backgroundColor:theme.overlay,justifyContent:'center',padding:20,gap:16}}>
     <Image source={{uri:imageUri}} accessibilityLabel={imageAlt||banner.title} contentFit="contain" cachePolicy="none"
       style={{width:'100%',height:'65%'}}/>
     <Button onPress={()=>setOpenUri(undefined)}>إغلاق الصورة</Button>
    </View>
   </Modal>:null}
  </View>;
}

export function openDiscoveryBanner(banner:PreviewBanner,onOpenStore:(id:number)=>void){
 const destination=banner.destination;
 if(destination.kind==='browse')router.replace({pathname:'/',params:{browse:'1'}});
 else if(destination.kind==='parcels')router.replace({pathname:'/',params:{parcels:'1'}});
 else if(destination.kind==='rides')router.replace({pathname:'/',params:{rides:'1'}});
 else if(destination.kind==='market')router.replace({pathname:'/',params:{market:'1'}});
 else if(destination.kind==='reservations')router.replace({pathname:'/',params:{reservations:'1'}});
 else if(destination.kind==='reservation_offer'&&destination.storeId&&destination.offerId)router.replace({pathname:'/',params:{reservations:'1',reservationStoreId:String(destination.storeId),reservationOfferId:String(destination.offerId)}});
 else if(destination.kind==='store'&&destination.storeId)onOpenStore(destination.storeId);
}
