import {PwaInstall} from '@bthwani/ui-expo/pwa';
import Feather from '@expo/vector-icons/Feather';
import {router} from 'expo-router';
import {Pressable,View,useWindowDimensions} from 'react-native';
import {Body,Stack} from '@bthwani/ui-expo/components';
import {controlMetrics,spacing} from '@bthwani/design-tokens';
import {useDesignTheme} from '@bthwani/ui-expo/theme';
import {BrandSignature} from '@bthwani/ui-expo/brand-signature';

export type CustomerPage='market'|'browse'|'favorites'|'orders'|'cart'|'account';
const links=[['market','الرئيسية','home'],['browse','المتاجر','grid'],['favorites','المفضلة','heart'],['orders','طلباتي','clipboard'],['cart','السلة','shopping-cart'],['account','حسابي','user']] as const;
function open(next:CustomerPage){
 router.replace(next==='market'?'/':{pathname:'/',params:next==='orders'?{orders:'1'}:next==='cart'?{cart:'1'}:next==='browse'?{browse:'1'}:next==='favorites'?{favorites:'1'}:{account:'1'}});
}
function Links({page,mobile,cartCount,onNavigate}:{page:CustomerPage;mobile:boolean;cartCount:number;onNavigate?:(p:CustomerPage)=>void}){
 const t=useDesignTheme();
 return <Stack flexDirection="row" flexWrap={mobile?undefined:"wrap"} alignItems="center" gap="xs">
  {links.filter(([id])=>!mobile||id!=='favorites').map(([id,label,icon])=><Pressable key={id} accessibilityRole="button" accessibilityLabel={label}
   aria-pressed={page===id} accessibilityState={{selected:page===id}} onPress={()=>onNavigate?onNavigate(id):open(id)}
   style={{flex:mobile?1:undefined,flexGrow:mobile?undefined:1,alignItems:'center',justifyContent:'center',
    minHeight:mobile?56:controlMetrics.compactHeight,borderRadius:controlMetrics.radius,
    paddingHorizontal:mobile?spacing.xxs:spacing.lg,backgroundColor:page===id?t.tint:t.surface,flexDirection:mobile?'column':'row',gap:mobile?spacing.xxs:spacing.sm}}>
   <Feather name={icon} size={20} color={page===id?t.accent:t.muted}/>
   {mobile?<Body size="caption" align="center" color={page===id?'accent':'text'}>{label}{id==='cart'&&cartCount>0?` (${cartCount})`:''}</Body>:
    <Body color={page===id?'accent':'text'} emphasis={page===id?'strong':undefined}>{label}{id==='cart'&&cartCount>0?` (${cartCount})`:''}</Body>}
  </Pressable>)}
 </Stack>;
}
type Utility='notifications'|'support';
export function CustomerNavigation({page,cartCount,onNavigate,onOpenUtility,locationLabel,onOpenLocation}:{page:CustomerPage;cartCount:number;onNavigate?:(p:CustomerPage)=>void;onOpenUtility?:(p:Utility)=>void;locationLabel?:string;onOpenLocation?:()=>void}){
 const t=useDesignTheme();
 const {width}=useWindowDimensions();
 const wide=width>=850;
 const accountLocation=page==='account'&&!!onOpenLocation;
 function location(){if(onOpenLocation){onOpenLocation();return}if(onNavigate){onNavigate('browse');return}router.replace({pathname:'/',params:{browse:'1',location:'1'}})}
 function utility(destination:Utility){
  if(onOpenUtility){onOpenUtility(destination);return}
  if(onNavigate){onNavigate(destination==='notifications'?'orders':'account');return}
  router.replace({pathname:'/',params:destination==='notifications'?{orders:'1'}:{support:'1'}});
 }
 const utilities=<Stack flexDirection="row" alignItems="center" gap="xs">
  {([['notifications','إشعارات الطلبات','bell'],['support','الدعم','message-circle']] as const).map(([id,label,icon])=>
   <Pressable key={id} accessibilityRole="button" accessibilityLabel={label} onPress={()=>utility(id)}
    style={{minWidth:controlMetrics.minWidth,minHeight:controlMetrics.compactHeight,alignItems:'center',justifyContent:'center'}}>
    <Feather name={icon} size={21} color={t.muted}/>
   </Pressable>)}
 </Stack>;
 const locationButton=<Pressable accessibilityRole="button" accessibilityLabel={onOpenLocation?`اختيار موقع التصفح · ${locationLabel??'الموقع'}`:'مناطق التوصيل'} onPress={location}
  style={{minHeight:controlMetrics.compactHeight,maxWidth:accountLocation?undefined:wide?300:132,paddingHorizontal:spacing.sm,
   borderRadius:controlMetrics.radius,backgroundColor:accountLocation?t.tint:undefined,flexDirection:'row',alignItems:'center',gap:spacing.xs}}>
  <Feather name="map-pin" size={20} color={t.accent}/>
  <View style={{flexShrink:1}}><Body color="accent">{accountLocation?'موقع التصفح · ':''}{locationLabel??(wide?'مناطق التوصيل':'الموقع')}</Body></View>
 </Pressable>;
 if(!wide)return <Stack gap="xs"><Stack background="surface" radius="card" padding="xs" flexDirection="row" alignItems="center">
  {!accountLocation?locationButton:null}
  <Stack flex={1} flexDirection="row" alignItems="center" gap="xs">
   <View style={{flex:1}}/>
   <BrandSignature appRole="customer" compact/>
   <View style={{flex:1}}/>
  </Stack>
  {utilities}
  <Pressable accessibilityRole="button" accessibilityLabel="المفضلة" aria-pressed={page==='favorites'} accessibilityState={{selected:page==='favorites'}} onPress={()=>onNavigate?onNavigate('favorites'):open('favorites')} style={{minWidth:controlMetrics.minWidth,minHeight:controlMetrics.compactHeight,alignItems:'center',justifyContent:'center'}}>
   <Feather name="heart" size={22} color={page==='favorites'?t.accent:t.muted}/>
  </Pressable>
 </Stack>{accountLocation?locationButton:null}<PwaInstall/></Stack>;
 return <Stack background="surface" radius="card" padding="md" gap="sm">
  <Stack flexDirection="row" flexWrap="wrap" alignItems="center" gap="sm">
   <BrandSignature appRole="customer"/>
   <View style={{flex:1}}/>
   {utilities}
   {!accountLocation?locationButton:null}
   <PwaInstall/>
  </Stack>
  <Links page={page} mobile={false} cartCount={cartCount} onNavigate={onNavigate}/>
  {accountLocation?locationButton:null}
 </Stack>;
}
export function CustomerMobileNavigation({page,cartCount,onNavigate}:{page:CustomerPage;cartCount:number;onNavigate?:(p:CustomerPage)=>void}){
 const {width}=useWindowDimensions();
 return width<850?<Stack background="surface" padding="xs"><Links page={page} mobile cartCount={cartCount} onNavigate={onNavigate}/></Stack>:null;
}
