import {useEffect,useState} from 'react';
import type {AllergenDeclaration,Offer,PublicOfferAllergenDetail,productClient} from '@bthwani/api-client';
import {Body,Button,Stack} from '@bthwani/ui/components';

type Client=ReturnType<typeof productClient>;
type Read={store:number;item:number;attempt:number;detail?:PublicOfferAllergenDetail;failed?:boolean};

export function useOfferAllergens(api:Client,store:number,item:number|null){
 const [attempt,setAttempt]=useState(0);
 const [read,setRead]=useState<Read>();
 useEffect(()=>{
  if(item===null){setRead(undefined);return}
  setRead(undefined);
  let active=true;
  void api.publicOfferAllergens(store,item).then(
   detail=>{if(active)setRead({store,item,attempt,detail})},
   ()=>{if(active)setRead({store,item,attempt,failed:true})});
  return ()=>{active=false};
 },[api,store,item,attempt]);
 const current=read?.store===store&&read.item===item&&read.attempt===attempt?read:undefined;
 return {detail:current?.detail,failed:!!current?.failed,retry:()=>setAttempt(n=>n+1)};
}

export function AllergenDisclosure({declaration}:{declaration:AllergenDeclaration|null}){
 return <Stack gap="xs" testID="offer-allergen-disclosure">
  <Body emphasis="strong">مسببات الحساسية حسب تصريح المتجر</Body>
  {declaration?<>
   {declaration.contains.length?<Body>يحتوي على {declaration.contains.join('، ')}</Body>:null}
   {declaration.mayContain.length?<Body>قد يحتوي على {declaration.mayContain.join('، ')}</Body>:null}
  </>:<Body color="muted">المعلومات غير معروفة.</Body>}
  <Body color="muted" size="caption">غياب المعلومات لا يعني خلو المنتج من مسببات الحساسية.</Body>
 </Stack>;
}

export function AllergenReadStatus({failed,retry}:{failed:boolean;retry:()=>void}){
 return failed?<Stack gap="xs">
  <Body role="alert" color="warning">تعذر التحقق من معلومات الحساسية.</Body>
  <Button compact variant="secondary" onPress={retry}>إعادة تحميل معلومات الحساسية</Button>
 </Stack>:<Body role="status" color="muted">جارٍ تحميل معلومات الحساسية…</Body>;
}

export function OptionAllergens({api,store,offer,onReload}:{api:Client;store:number;offer:Offer;onReload:()=>void}){
 const [open,setOpen]=useState(false);
 const read=useOfferAllergens(api,store,open?offer.id:null);
 const detail=read.detail;
 return <Stack gap="xs">
  <Button compact variant="ghost" expanded={open} onPress={()=>setOpen(v=>!v)}>{open?'إخفاء معلومات الحساسية':'عرض معلومات الحساسية'}</Button>
  {open?(detail?.kind==='fixed'&&detail.offer.title===offer.title&&detail.offer.unit===offer.unit&&
   detail.offer.productTitle===offer.productTitle&&detail.offer.optionLabel===offer.optionLabel?
   <AllergenDisclosure declaration={detail.declaration}/>:
   detail?<Stack gap="xs">
    <Body role="status" color="warning">تغيّرت هوية العرض. حدّث الخيارات لعرض معلومات الحساسية الحالية.</Body>
    <Button compact variant="secondary" onPress={onReload}>تحديث الخيارات</Button>
   </Stack>:<AllergenReadStatus failed={read.failed} retry={read.retry}/>):null}
 </Stack>;
}
