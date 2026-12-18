import Feather from '@expo/vector-icons/Feather';
import {router} from 'expo-router';
import {Pressable,useWindowDimensions} from 'react-native';
import {Body,Stack} from '@bthwani/ui-expo/components';
import {useDesignTheme} from '@bthwani/ui-expo/theme';

export type CustomerPage='market'|'orders'|'cart'|'account';
const links=[['market','المتاجر','grid'],['orders','طلباتي','clipboard'],['cart','السلة','shopping-cart'],['account','حسابي','user']] as const;
function open(next:CustomerPage){
 router.replace(next==='market'?'/':{pathname:'/',params:next==='orders'?{orders:'1'}:next==='cart'?{cart:'1'}:{account:'1'}});
}
function Links({page,mobile,cartCount}:{page:CustomerPage;mobile:boolean;cartCount:number}){
 const t=useDesignTheme();
 return <Stack flexDirection="row" alignItems="center" gap="xs">
  {links.map(([id,label,icon])=><Pressable key={id} accessibilityRole="button" accessibilityLabel={label}
   accessibilityState={{selected:page===id}} onPress={()=>open(id)}
   style={{flex:mobile?1:undefined,alignItems:'center',justifyContent:'center',minHeight:mobile?56:42,borderRadius:12,
    paddingHorizontal:mobile?8:16,backgroundColor:page===id?t.tint:t.surface,flexDirection:mobile?'column':'row',gap:mobile?2:8}}>
   <Feather name={icon} size={20} color={page===id?t.accent:t.muted}/>
   <Body color={page===id?'accent':'text'} emphasis={page===id?'strong':undefined}>{label}{id==='cart'&&cartCount>0?` (${cartCount})`:''}</Body>
  </Pressable>)}
 </Stack>;
}
export function CustomerNavigation({page,cartCount}:{page:CustomerPage;cartCount:number}){
 const t=useDesignTheme();
 const {width}=useWindowDimensions();
 const wide=width>=850;
 return <Stack background="surface" radius="card" padding="md" gap="sm"
  flexDirection="row" alignItems="center">
  <Stack flex={1} flexDirection="row" alignItems="center" gap="sm">
   <Feather name="shopping-bag" size={30} color={t.accent}/>
   <Body emphasis="wordmark" color="accent">بثواني</Body>
  </Stack>
  {wide?<Links page={page} mobile={false} cartCount={cartCount}/>:null}
 </Stack>;
}
export function CustomerMobileNavigation({page,cartCount}:{page:CustomerPage;cartCount:number}){
 const {width}=useWindowDimensions();
 return width<850?<Stack background="surface" padding="xs"><Links page={page} mobile cartCount={cartCount}/></Stack>:null;
}
