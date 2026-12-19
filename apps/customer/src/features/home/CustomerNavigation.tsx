import Feather from '@expo/vector-icons/Feather';
import {router} from 'expo-router';
import {Pressable,View,useWindowDimensions} from 'react-native';
import {Body,Stack} from '@bthwani/ui-expo/components';
import {useDesignTheme} from '@bthwani/ui-expo/theme';

export type CustomerPage='market'|'browse'|'favorites'|'orders'|'cart'|'account';
const links=[['market','الرئيسية','home'],['browse','المتاجر','grid'],['favorites','المفضلة','heart'],['orders','طلباتي','clipboard'],['cart','السلة','shopping-cart'],['account','حسابي','user']] as const;
function open(next:CustomerPage){
 router.replace(next==='market'?'/':{pathname:'/',params:next==='orders'?{orders:'1'}:next==='cart'?{cart:'1'}:next==='browse'?{browse:'1'}:next==='favorites'?{favorites:'1'}:{account:'1'}});
}
function Links({page,mobile,cartCount}:{page:CustomerPage;mobile:boolean;cartCount:number}){
 const t=useDesignTheme();
 return <Stack flexDirection="row" alignItems="center" gap="xs">
  {links.filter(([id])=>!mobile||id!=='favorites').map(([id,label,icon])=><Pressable key={id} accessibilityRole="button" accessibilityLabel={label}
   aria-pressed={page===id} accessibilityState={{selected:page===id}} onPress={()=>open(id)}
   style={{flex:mobile?1:undefined,alignItems:'center',justifyContent:'center',minHeight:mobile?56:42,borderRadius:12,
    paddingHorizontal:mobile?2:16,backgroundColor:page===id?t.tint:t.surface,flexDirection:mobile?'column':'row',gap:mobile?2:8}}>
   <Feather name={icon} size={20} color={page===id?t.accent:t.muted}/>
   {mobile?<Body size="caption" align="center" color={page===id?'accent':'text'}>{label}{id==='cart'&&cartCount>0?` (${cartCount})`:''}</Body>:
    <Body color={page===id?'accent':'text'} emphasis={page===id?'strong':undefined}>{label}{id==='cart'&&cartCount>0?` (${cartCount})`:''}</Body>}
  </Pressable>)}
 </Stack>;
}
export function CustomerNavigation({page,cartCount}:{page:CustomerPage;cartCount:number}){
 const t=useDesignTheme();
 const {width}=useWindowDimensions();
 const wide=width>=850;
 function location(){router.replace({pathname:'/',params:{browse:'1',location:'1'}})}
 const locationButton=<Pressable accessibilityRole="button" accessibilityLabel="مناطق التوصيل" onPress={location}
  style={{padding:10,flexDirection:'row',alignItems:'center',gap:4}}>
  <Feather name="map-pin" size={20} color={t.accent}/>
  <Body color="accent"> {wide?'مناطق التوصيل':'الموقع'}</Body>
 </Pressable>;
 if(!wide)return <Stack background="surface" radius="card" padding="xs" flexDirection="row" alignItems="center">
  {locationButton}
  <Stack flex={1} flexDirection="row" alignItems="center" gap="xs">
   <View style={{flex:1}}/>
   <Feather name="shopping-bag" size={27} color={t.action}/>
   <Body emphasis="wordmark" color="accent">بثواني</Body>
   <View style={{flex:1}}/>
  </Stack>
  <Pressable accessibilityRole="button" accessibilityLabel="المفضلة" aria-pressed={page==='favorites'} accessibilityState={{selected:page==='favorites'}} onPress={()=>open('favorites')} style={{padding:10}}>
   <Feather name="heart" size={22} color={page==='favorites'?t.accent:t.muted}/>
  </Pressable>
 </Stack>;
 return <Stack background="surface" radius="card" padding="md" gap="sm"
  flexDirection="row" alignItems="center">
  <Stack flex={1} flexDirection="row" alignItems="center" gap="sm">
   <Feather name="shopping-bag" size={30} color={t.action}/>
   <Stack gap="none">
    <Body emphasis="strong" color="accent">بثواني</Body>
    <Body align="center" emphasis="wordmark" color="accent">BTHWANI</Body>
   </Stack>
  </Stack>
  <Links page={page} mobile={false} cartCount={cartCount}/>
  {locationButton}
 </Stack>;
}
export function CustomerMobileNavigation({page,cartCount}:{page:CustomerPage;cartCount:number}){
 const {width}=useWindowDimensions();
 return width<850?<Stack background="surface" padding="xs"><Links page={page} mobile cartCount={cartCount}/></Stack>:null;
}
